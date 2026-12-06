"""Phase B.2 & B.3: Reforged-Legal High-Leverage Action Space + Hierarchical CRN Searcher.

Strictly obeys:
  1. Zero Fog-of-War leakage: candidate generation & search rollouts operate ONLY on publicly visible
     state cloned via `b.clone_for_public_search(...)` inside `b.public_decision_mask()`.
  2. Exact Reforged 0.9.3 Hard Constraints:
     - `actives.recover` ONLY when `b.can_use_recover(actor)` (0 tiles moved & 0 skills used; `Wait -> Recover` allowed,
       `Berserk/Move/Attack -> Recover` strictly excluded).
     - `Quick Hands` tracks `quick_hands_spent` (1 free swap/turn, never Shields, never 2H melee <-> 2H melee).
     - `Throw Net`: 5 AP, range 1..2; `Disarm`: 5 AP, range 1..3; `Pale Summon`: MaxRange=1.
  3. Strict Common Random Numbers (CRN) with per-round/per-actor synchronization so differing action
     lengths never desynchronize subsequent units' combat dice.
  4. Perspective Symmetry: uses only `actor.side == 0` vs `!= 0` (mirror self-play preserves exact 50.00%).
  5. Zero camp-name hardcoding: all tactical regimes & candidates inspect ONLY publicly observable
     unit stats, weapons, skills, perks, and terrain.
"""
from __future__ import annotations

import copy
import math
import pathlib
import sys
import zlib
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.engine import (
    MORALE_FLEEING,
    ActorState,
    HeadlessBattle,
    SkillState,
)
from tools.headless_bb.hex_numba import compute_reachable_dijkstra, has_line_of_sight


@dataclass
class ActionCandidate:
    """One atomic, Reforged-0.9.3-legal tactical action candidate."""
    kind: str
    dest_tile: int = -1
    target_uid: int = -1
    skill_id: str = ""
    bag_idx: int = -1
    extra: str = ""
    prio: float = 0.0

    def signature(self) -> Tuple[str, int, int, str, int]:
        return (self.kind, self.dest_tile, self.target_uid, self.skill_id, self.bag_idx)


def _is_high_threat_enemy(e: ActorState) -> bool:
    if "racial.champion" in e.effects:
        return True
    return e.cls in (
        "executioner",
        "desert_devil",
        "desert_stalker",
        "nomad_leader",
        "necromancer",
        "rf_banshee",
        "ghost",
        "rf_zombie_hero",
        "rf_zombie_hero_bodyguard",
        "barbarian_champion",
        "orc_warlord",
        "orc_berserker",
        "knight",
        "rf_knight_anointed",
        "swordmaster",
        "hedge_knight",
        "assassin",
        "skeleton_priest",
        "goblin_shaman",
        "goblin_overseer",
        "lindwurm",
        "unhold",
    )


def _is_hvt_caster_or_sniper(e: ActorState) -> bool:
    if e.cls in ("necromancer", "rf_banshee", "ghost", "skeleton_priest", "goblin_shaman", "goblin_overseer", "desert_stalker", "master_archer"):
        return True
    return any(
        sid in e.skills
        for sid in ("actives.raise_undead", "actives.horror", "actives.miasma", "actives.insect_swarm", "actives.root")
    )


def _enemy_threat_score(e: ActorState) -> float:
    sc = 10.0
    if "racial.champion" in e.effects:
        sc += 45.0
    if _is_hvt_caster_or_sniper(e):
        sc += 55.0
    elif e.is_armed_ranged:
        sc += 30.0
    elif _is_high_threat_enemy(e):
        sc += 42.0
    elif e.main is not None and e.main.is_2h:
        sc += 24.0
    if e.morale == MORALE_FLEEING:
        sc *= 0.25
    if e.is_stunned or e.disarm_turns > 0:
        sc *= 0.45
    return sc


def _can_afford_basic(b: HeadlessBattle, actor: ActorState, sk: SkillState, add_tiles: int = 0, dest_tile: int = -1) -> Tuple[bool, int, int]:
    ap_c, fat_c = b.effective_skill_cost(actor, sk, add_tiles=add_tiles, dest_tile=dest_tile)
    if actor.ap < ap_c:
        return False, ap_c, fat_c
    if actor.uses_fatigue() and actor.fat + fat_c > actor.fat_max:
        return False, ap_c, fat_c
    return True, ap_c, fat_c


def _swap_ap_for_bag_item(actor: ActorState, bag_idx: int) -> int:
    if bag_idx < 0 or bag_idx >= len(actor.bag):
        return 99
    new_it = actor.bag[bag_idx]
    old_main = actor.main
    has_qh = ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks)
    need_drop_off = new_it.is_2h and actor.off is not None
    is_both_2h = (
        old_main is not None
        and old_main.is_melee
        and old_main.is_2h
        and new_it.is_melee
        and new_it.is_2h
    )
    if has_qh and not actor.quick_hands_spent and not new_it.is_shield and not need_drop_off and not is_both_2h:
        return 0
    return 4


def _call_base_step(base_policy: CrownJewelsAutopilotPolicy, b: HeadlessBattle, actor: ActorState):
    if isinstance(base_policy, OfflineCRNSearchPolicy):
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)
    return base_policy._step_turn_public(b, actor)


def execute_candidate(
    b: HeadlessBattle,
    actor: ActorState,
    cand: ActionCandidate,
    base_policy: CrownJewelsAutopilotPolicy,
) -> Any:
    """Execute one strictly Reforged-0.9.3-legal `ActionCandidate` on battle `b`."""
    k = cand.kind
    if k == "gen75_base":
        return _call_base_step(base_policy, b, actor)

    if k == "wait":
        if not actor.wait_spent:
            return "WAIT"
        return "END"

    if k == "recover":
        return True if b.execute_recover(actor) else "END"

    if k == "indomitable":
        sk = actor.skills.get("actives.indomitable")
        if sk is not None and "effects.indomitable" not in actor.effects:
            ok, _, _ = _can_afford_basic(b, actor, sk)
            if ok:
                base_policy._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                actor.effects.add("effects.indomitable")
                return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "adrenaline":
        sk = actor.skills.get("actives.adrenaline")
        if sk is not None and "effects.adrenaline" not in actor.effects:
            ok, _, _ = _can_afford_basic(b, actor, sk)
            if ok:
                base_policy._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                actor.effects.add("effects.adrenaline")
                return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "shieldwall":
        sk = actor.skills.get("actives.shieldwall")
        if sk is not None and actor.has_shield and "effects.shieldwall" not in actor.effects:
            ok, _, _ = _can_afford_basic(b, actor, sk)
            if ok:
                base_policy._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                actor.effects.add("effects.shieldwall")
                if actor.side == 0:
                    b.stats["p_sw"] += 1
                else:
                    b.stats["e_sw"] += 1
                return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "spearwall":
        sk = actor.skills.get("actives.spearwall")
        if sk is not None and "effects.spearwall" not in actor.effects:
            ok, _, _ = _can_afford_basic(b, actor, sk)
            if ok:
                base_policy._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                actor.effects.add("effects.spearwall")
                return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "take_aim":
        sk = actor.skills.get("actives.rf_take_aim")
        if sk is not None and "effects.rf_take_aim" not in actor.effects:
            ok, _, _ = _can_afford_basic(b, actor, sk)
            if ok:
                base_policy._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                actor.effects.add("effects.rf_take_aim")
                return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "qh_net":
        if cand.bag_idx >= 0:
            if not b.swap_bag_weapon(actor, cand.bag_idx):
                return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)
        tn = actor.skills.get("actives.throw_net")
        if tn is not None and 0 <= cand.target_uid < len(b.actors):
            tgt = b.actors[cand.target_uid]
            d_nt = b.tile_dist(actor.tile, tgt.tile)
            if (
                tgt.alive and tgt.side != actor.side and not tgt.is_rooted and not tgt.imm_root and tgt.base_body_reach < 9
                and tn.min_r <= d_nt <= tn.max_r
                and abs(int(b.levels[actor.tile]) - int(b.levels[tgt.tile])) <= max(2, tn.max_lvl)
            ):
                ok, _, _ = _can_afford_basic(b, actor, tn)
                if ok:
                    base_policy._consume_skill_cost_and_ammo(b, actor, tn)
                    actor.used_skill_this_turn = True
                    tgt.effects.add("effects.net")
                    actor.off = None
                    actor.skills.pop("actives.throw_net", None)
                    b.mark_pos_dirty()
                    return True
        return True if cand.bag_idx >= 0 else CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "qh_disarm":
        if cand.bag_idx >= 0:
            if not b.swap_bag_weapon(actor, cand.bag_idx):
                return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)
        dis = actor.skills.get("actives.disarm")
        if dis is not None and 0 <= cand.target_uid < len(b.actors):
            tgt = b.actors[cand.target_uid]
            if tgt.alive and tgt.side != actor.side and not tgt.imm_disarm and tgt.disarm_turns == 0 and dis.min_r <= b.tile_dist(actor.tile, tgt.tile) <= dis.max_r:
                ok, _, _ = _can_afford_basic(b, actor, dis)
                if ok:
                    base_policy._consume_skill_cost_and_ammo(b, actor, dis)
                    b.execute_attack_hit(actor, tgt, dis, allow_diversion=False)
                    return True
        return True if cand.bag_idx >= 0 else CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "qh_polearm":
        if cand.bag_idx >= 0:
            if not b.swap_bag_weapon(actor, cand.bag_idx):
                return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)
        sk = base_policy._best_primary_attack_skill(actor)
        if sk is not None and 0 <= cand.target_uid < len(b.actors):
            tgt = b.actors[cand.target_uid]
            d = b.tile_dist(actor.tile, tgt.tile)
            if tgt.alive and tgt.side != actor.side and sk.min_r <= d <= sk.max_r and (not sk.is_ranged or b.has_usable_ammo(actor)):
                ok, _, _ = _can_afford_basic(b, actor, sk)
                if ok:
                    base_policy._consume_skill_cost_and_ammo(b, actor, sk)
                    b.execute_attack_hit(actor, tgt, sk, allow_diversion=sk.is_ranged)
                    return True
        return True if cand.bag_idx >= 0 else CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k in ("stun", "disarm", "push_ctrl", "attack_alt", "decapitate", "aimed_shot"):
        sk = actor.skills.get(cand.skill_id)
        if sk is not None and 0 <= cand.target_uid < len(b.actors):
            tgt = b.actors[cand.target_uid]
            if tgt.alive and tgt.side != actor.side:
                d = b.tile_dist(actor.tile, tgt.tile)
                max_r_eff = sk.max_r + (max(0, int(b.levels[actor.tile]) - int(b.levels[tgt.tile])) if sk.is_ranged else 0)
                if (
                    sk.min_r <= d <= max_r_eff
                    and abs(int(b.levels[actor.tile]) - int(b.levels[tgt.tile])) <= sk.max_lvl
                    and (not sk.is_ranged or b.has_usable_ammo(actor))
                ):
                    ok, _, _ = _can_afford_basic(b, actor, sk)
                    if ok:
                        base_policy._consume_skill_cost_and_ammo(b, actor, sk)
                        b.execute_attack_hit(actor, tgt, sk, allow_diversion=sk.is_ranged)
                        return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "rotation_syn":
        rot = actor.skills.get("actives.rotation")
        if rot is not None and 0 <= cand.target_uid < len(b.actors):
            ally = b.actors[cand.target_uid]
            if ally.alive and ally.side == actor.side and not ally.is_rooted and not ally.imm_kb and b.tile_dist(actor.tile, ally.tile) == 1 and abs(int(b.levels[actor.tile]) - int(b.levels[ally.tile])) <= 1:
                ok, _, _ = _can_afford_basic(b, actor, rot)
                if ok:
                    t_me = actor.tile
                    t_al = ally.tile
                    actor.tile = t_al
                    ally.tile = t_me
                    b.occ_actor[t_al] = actor.uid
                    b.occ_actor[t_me] = ally.uid
                    base_policy._consume_skill_cost_and_ammo(b, actor, rot)
                    actor.used_skill_this_turn = True
                    actor.effects.discard("effects.shieldwall")
                    ally.effects.discard("effects.shieldwall")
                    b.mark_pos_dirty()
                    b.refresh_auras()
                    b.check_and_mark_company_contact()
                    return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k in ("yield_step", "move_alt"):
        if 0 <= cand.dest_tile < b.n_tiles and cand.dest_tile != actor.tile and b.occ_actor[cand.dest_tile] < 0 and not actor.is_rooted:
            avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
            best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                actor.tile, actor.side, actor.ap, avail_fat,
                actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            )
            if int(best_ap[cand.dest_tile]) <= actor.ap:
                if b.move_actor_along_path(actor, cand.dest_tile, int(best_ap[cand.dest_tile]), int(best_fat[cand.dest_tile]), int(best_steps[cand.dest_tile])):
                    return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    if k == "mentor_screen_summon":
        tmpl = cand.extra if cand.extra in ("skeleton", "zombie") else "skeleton"
        sk_id = "actives.pale_summon_skeleton" if tmpl == "skeleton" else "actives.pale_summon_zombie"
        sk = actor.skills.get(sk_id)
        free_left = b.skel_free_left if tmpl == "skeleton" else b.zombie_free_left
        if sk is not None and free_left > 0 and 0 <= cand.dest_tile < b.n_tiles and b.occ_actor[cand.dest_tile] < 0 and b.static_blocked[cand.dest_tile] == 0:
            ok, _, _ = _can_afford_basic(b, actor, sk)
            max_sr = max(1, int(sk.max_r))
            if (
                ok
                and 1 <= b.tile_dist(actor.tile, cand.dest_tile) <= max_sr
                and abs(int(b.levels[actor.tile]) - int(b.levels[cand.dest_tile])) <= max(1, int(sk.max_lvl))
            ):
                base_policy._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                if tmpl == "skeleton":
                    b.skel_free_left = max(0, b.skel_free_left - 1)
                else:
                    b.zombie_free_left = max(0, b.zombie_free_left - 1)
                b.summon_charges_left = b.zombie_free_left + b.skel_free_left
                if actor.side == 0:
                    b.stats["p_sum"] += 1
                b.spawn_unit_from_template(tmpl, cand.dest_tile)
                return True
        return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)

    return CrownJewelsAutopilotPolicy._step_turn_public(base_policy, b, actor)


def _probe_gen75_action(b: HeadlessBattle, actor: ActorState, base_policy: CrownJewelsAutopilotPolicy) -> Tuple[str, int, int]:
    """Quickly inspect what `gen75_base` does on a lightweight public clone so we can deduplicate alternatives."""
    cl = b.clone_for_public_search(rng_seed=99991, ai_rng_seed=99992)
    a_cl = cl.actors[actor.uid]
    pre_tile = a_cl.tile
    pre_fat = a_cl.fat
    pre_sw = "effects.shieldwall" in a_cl.effects
    pre_ind = "effects.indomitable" in a_cl.effects
    pre_adr = "effects.adrenaline" in a_cl.effects
    pre_e_hp = {e.uid: (e.hp, e.body_armor + e.head_armor, e.is_stunned, e.disarm_turns, "effects.net" in e.effects, e.tile) for e in cl.actors if e.alive and e.side != a_cl.side}

    res = _call_base_step(base_policy, cl, a_cl)
    if res == "WAIT":
        return ("wait", pre_tile, -1)
    if a_cl.is_turn_done and a_cl.ap == 0 and a_cl.fat < pre_fat:
        return ("recover", pre_tile, -1)
    if not pre_sw and "effects.shieldwall" in a_cl.effects:
        return ("shieldwall", a_cl.tile, -1)
    if not pre_ind and "effects.indomitable" in a_cl.effects:
        return ("indomitable", a_cl.tile, -1)
    if not pre_adr and "effects.adrenaline" in a_cl.effects:
        return ("adrenaline", a_cl.tile, -1)
    for uid, pre_st in pre_e_hp.items():
        e = cl.actors[uid]
        cur_st = (e.hp if e.alive else -1, (e.body_armor + e.head_armor) if e.alive else -1, e.is_stunned, e.disarm_turns, "effects.net" in e.effects, e.tile)
        if cur_st != pre_st:
            return ("attack_or_ctrl", a_cl.tile, uid)
    if a_cl.tile != pre_tile:
        return ("move", a_cl.tile, -1)
    return ("other", a_cl.tile, -1)


def generate_legal_candidates(
    b: HeadlessBattle,
    actor: ActorState,
    base_policy: CrownJewelsAutopilotPolicy,
    max_candidates: int = 4,
) -> List[ActionCandidate]:
    """Generate 1..`max_candidates` strictly Reforged-legal, publicly observable, genuinely distinct candidates."""
    cands: List[ActionCandidate] = [ActionCandidate(kind="gen75_base", dest_tile=actor.tile, prio=999.0)]
    if not actor.alive or actor.ap < 2:
        return cands

    vis_enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
    if not vis_enemies:
        return cands

    my_zoc = b.zoc_count_at(actor.tile, actor.side)
    g75_kind, g75_dest, g75_tgt = _probe_gen75_action(b, actor, base_policy)
    alts: List[ActionCandidate] = []

    # 1. Legal Reforged Recover (Hard Constraint: NEVER after move/skill/Berserk; TurnStart & Wait->Recover legal!)
    if b.can_use_recover(actor) and g75_kind != "recover":
        fat_pct = actor.fat / float(max(1, actor.fat_max))
        if fat_pct >= 0.48:
            alts.append(ActionCandidate(kind="recover", dest_tile=actor.tile, skill_id="actives.recover", prio=74.0 + fat_pct * 30.0))

    # 2. Berserk / Crisis Stance Follow-ups (`Indomitable`, `Adrenaline`, `Shieldwall`)
    if "actives.indomitable" in actor.skills and "effects.indomitable" not in actor.effects and g75_kind != "indomitable":
        ok, _, _ = _can_afford_basic(b, actor, actor.skills["actives.indomitable"])
        if ok and (my_zoc >= 1 or actor.berserk_spent_this_turn or actor.hp_pct < 0.75):
            alts.append(ActionCandidate(
                kind="indomitable", dest_tile=actor.tile, skill_id="actives.indomitable",
                prio=92.0 if (actor.berserk_spent_this_turn or my_zoc >= 2 or actor.hp_pct < 0.65) else 68.0,
            ))

    if "actives.adrenaline" in actor.skills and "effects.adrenaline" not in actor.effects and g75_kind != "adrenaline":
        ok, _, _ = _can_afford_basic(b, actor, actor.skills["actives.adrenaline"])
        if ok and (actor.berserk_spent_this_turn or my_zoc >= 1 or min(b.tile_dist(actor.tile, e.tile) for e in vis_enemies) <= 3):
            alts.append(ActionCandidate(
                kind="adrenaline", dest_tile=actor.tile, skill_id="actives.adrenaline",
                prio=86.0 if actor.berserk_spent_this_turn else 66.0,
            ))

    if actor.has_shield and "actives.shieldwall" in actor.skills and "effects.shieldwall" not in actor.effects and g75_kind != "shieldwall":
        ok, _, _ = _can_afford_basic(b, actor, actor.skills["actives.shieldwall"])
        enemy_ranged_cnt = sum(1 for e in vis_enemies if e.is_armed_ranged and e.morale != MORALE_FLEEING)
        if ok and (my_zoc >= 1 or actor.berserk_spent_this_turn or (b.round <= 2 and enemy_ranged_cnt >= 3)):
            alts.append(ActionCandidate(
                kind="shieldwall", dest_tile=actor.tile, skill_id="actives.shieldwall",
                prio=88.0 if (my_zoc >= 2 or actor.hp_pct < 0.70 or enemy_ranged_cnt >= 4) else 72.0,
            ))

    # 3. Quick Hands / Bag Throw Net (Reforged: 5 AP, range 1..2, target base_reach < 9)
    net_targets = [
        e for e in vis_enemies
        if e.morale != MORALE_FLEEING and not e.is_rooted and not e.imm_root and e.base_body_reach < 9
        and 1 <= b.tile_dist(actor.tile, e.tile) <= 2
        and (_is_high_threat_enemy(e) or e.hp >= 75)
    ]
    if net_targets:
        best_nt = max(net_targets, key=_enemy_threat_score)
        if "actives.throw_net" in actor.skills:
            ok, _, _ = _can_afford_basic(b, actor, actor.skills["actives.throw_net"])
            if ok and not (g75_kind == "attack_or_ctrl" and g75_tgt == best_nt.uid):
                alts.append(ActionCandidate(
                    kind="qh_net", dest_tile=actor.tile, target_uid=best_nt.uid,
                    skill_id="actives.throw_net", bag_idx=-1,
                    prio=96.0 if _is_high_threat_enemy(best_nt) else 75.0,
                ))
        else:
            net_bi = next((i for i, bi in enumerate(actor.bag) if bi.id in ("tool.throwing_net", "tool.reinforced_throwing_net")), -1)
            if net_bi >= 0:
                sw_ap = _swap_ap_for_bag_item(actor, net_bi)
                if actor.ap >= sw_ap + 5 and (not actor.uses_fatigue() or actor.fat + 15 <= actor.fat_max):
                    alts.append(ActionCandidate(
                        kind="qh_net", dest_tile=actor.tile, target_uid=best_nt.uid,
                        skill_id="actives.throw_net", bag_idx=net_bi,
                        prio=95.0 if _is_high_threat_enemy(best_nt) else 74.0,
                    ))

    # 4. Quick Hands / Direct Whip Disarm (Reforged: 5 AP, range 1..3)
    dis_targets = [
        e for e in vis_enemies
        if e.morale != MORALE_FLEEING and not e.imm_disarm and e.disarm_turns == 0 and not e.is_stunned
        and not e.is_armed_ranged and 1 <= b.tile_dist(actor.tile, e.tile) <= 3
        and (_is_high_threat_enemy(e) or (e.main is not None and e.main.is_2h))
    ]
    if dis_targets:
        best_dt = max(dis_targets, key=_enemy_threat_score)
        if "actives.disarm" in actor.skills:
            ok, _, _ = _can_afford_basic(b, actor, actor.skills["actives.disarm"])
            if ok and not (g75_kind == "attack_or_ctrl" and g75_tgt == best_dt.uid):
                alts.append(ActionCandidate(kind="disarm", dest_tile=actor.tile, target_uid=best_dt.uid, skill_id="actives.disarm", prio=93.0))
        else:
            whip_bi = next((i for i, bi in enumerate(actor.bag) if "whip" in bi.id.lower() or "whip" in bi.script.lower()), -1)
            if whip_bi >= 0:
                sw_ap = _swap_ap_for_bag_item(actor, whip_bi)
                if actor.ap >= sw_ap + 5 and (not actor.uses_fatigue() or actor.fat + 20 <= actor.fat_max):
                    alts.append(ActionCandidate(kind="qh_disarm", dest_tile=actor.tile, target_uid=best_dt.uid, skill_id="actives.disarm", bag_idx=whip_bi, prio=92.0))

    # 5. Stun (`knock_out` / `strike_down`) & Displacement (`hook` / `repel` / `knock_back` / `rf_shield_bash` / `rf_pummel`)
    for stun_id in ("actives.knock_out", "actives.strike_down"):
        st_sk = actor.skills.get(stun_id)
        if st_sk is not None and _can_afford_basic(b, actor, st_sk)[0]:
            st_tgts = [
                e for e in vis_enemies
                if e.morale != MORALE_FLEEING and not e.imm_stun and not e.is_stunned
                and "effects.indomitable" not in e.effects
                and st_sk.min_r <= b.tile_dist(actor.tile, e.tile) <= st_sk.max_r
                and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= st_sk.max_lvl
            ]
            if st_tgts:
                bt = max(st_tgts, key=_enemy_threat_score)
                if not (g75_kind == "attack_or_ctrl" and g75_tgt == bt.uid):
                    alts.append(ActionCandidate(kind="stun", dest_tile=actor.tile, target_uid=bt.uid, skill_id=stun_id, prio=90.0 if _is_high_threat_enemy(bt) else 70.0))

    # Exact Reforged `rf_shield_bash_skill.nut`: filters strictly by `!IsImmuneToDaze` (NOT knockback/root immunity!)
    sb_sk = actor.skills.get("actives.rf_shield_bash")
    if sb_sk is not None and _can_afford_basic(b, actor, sb_sk)[0]:
        sb_tgts = [
            e for e in vis_enemies
            if e.morale != MORALE_FLEEING and not e.imm_daze and e.daze_turns == 0 and "effects.dazed" not in e.effects
            and sb_sk.min_r <= b.tile_dist(actor.tile, e.tile) <= sb_sk.max_r
            and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= sb_sk.max_lvl
        ]
        if sb_tgts:
            bt = max(sb_tgts, key=lambda e: _enemy_threat_score(e) + (35.0 if e.main is not None and e.main.is_2h else 0.0))
            if not (g75_kind == "attack_or_ctrl" and g75_tgt == bt.uid):
                alts.append(ActionCandidate(kind="push_ctrl", dest_tile=actor.tile, target_uid=bt.uid, skill_id="actives.rf_shield_bash", prio=84.0))

    for ctrl_id in ("actives.hook", "actives.repel", "actives.knock_back", "actives.rf_pummel"):
        c_sk = actor.skills.get(ctrl_id)
        if c_sk is None or not _can_afford_basic(b, actor, c_sk)[0]:
            continue
        ctrl_tgts = [
            e for e in vis_enemies
            if e.morale != MORALE_FLEEING and not e.imm_kb and not e.is_rooted and "effects.indomitable" not in e.effects
            and c_sk.min_r <= b.tile_dist(actor.tile, e.tile) <= c_sk.max_r
            and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= c_sk.max_lvl
        ]
        if ctrl_tgts:
            bt = max(ctrl_tgts, key=lambda e: _enemy_threat_score(e) + (35.0 if int(b.levels[e.tile]) > int(b.levels[actor.tile]) else 0.0) + (30.0 if "effects.shieldwall" in e.effects else 0.0))
            if not (g75_kind == "attack_or_ctrl" and g75_tgt == bt.uid):
                alts.append(ActionCandidate(kind="push_ctrl", dest_tile=actor.tile, target_uid=bt.uid, skill_id=ctrl_id, prio=81.0))
            break

    # 6. Specialized Skills (`rf_take_aim`, `aimed_shot`, `decapitate`, `attack_alt`)
    pri_sk = base_policy._best_primary_attack_skill(actor)
    if pri_sk is not None and (not pri_sk.is_ranged or b.has_usable_ammo(actor)) and _can_afford_basic(b, actor, pri_sk)[0]:
        atk_tgts = []
        for e in vis_enemies:
            d = b.tile_dist(actor.tile, e.tile)
            max_r_eff = pri_sk.max_r + (max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile])) if pri_sk.is_ranged else 0)
            if pri_sk.min_r <= d <= max_r_eff and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= pri_sk.max_lvl:
                if pri_sk.is_ranged and not has_line_of_sight(
                    actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision),
                    b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup
                ):
                    continue
                if g75_kind == "attack_or_ctrl" and e.uid == g75_tgt:
                    continue
                hc = b.calc_hitchance(actor, e, pri_sk)
                ehp, earm = b.expected_damage_against(actor, e, pri_sk)
                sc = _enemy_threat_score(e) + (ehp + earm * 0.35) * (hc / 100.0) + (55.0 if ehp * 1.15 >= e.hp else 0.0)
                atk_tgts.append((sc, e))
        if atk_tgts:
            atk_tgts.sort(key=lambda x: x[0], reverse=True)
            top_e = atk_tgts[0][1]
            alts.append(ActionCandidate(kind="attack_alt", dest_tile=actor.tile, target_uid=top_e.uid, skill_id=pri_sk.id, prio=88.0 if _is_high_threat_enemy(top_e) else 72.0))

    ta_sk = actor.skills.get("actives.rf_take_aim")
    if ta_sk is not None and "effects.rf_take_aim" not in actor.effects and actor.main is not None and actor.main.is_xbow and actor.main.is_loaded and my_zoc == 0:
        ok_ta, ap_ta, _ = _can_afford_basic(b, actor, ta_sk)
        sb_sk = actor.skills.get("actives.shoot_bolt")
        if ok_ta and sb_sk is not None and actor.ap >= ap_ta + sb_sk.ap:
            if any(_is_high_threat_enemy(e) and sb_sk.min_r <= b.tile_dist(actor.tile, e.tile) <= sb_sk.max_r + max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile])) for e in vis_enemies):
                alts.append(ActionCandidate(kind="take_aim", dest_tile=actor.tile, skill_id="actives.rf_take_aim", prio=93.0))

    dec_sk = actor.skills.get("actives.decapitate")
    if dec_sk is not None and _can_afford_basic(b, actor, dec_sk)[0]:
        has_necro_vis = any(e.cls == "necromancer" for e in vis_enemies)
        dec_tgts = [
            e for e in vis_enemies
            if dec_sk.min_r <= b.tile_dist(actor.tile, e.tile) <= dec_sk.max_r
            and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= dec_sk.max_lvl
            and "skeleton" not in e.flags
            and (e.hp_pct <= 0.60 or (has_necro_vis and "undead" in e.flags and e.hp_pct <= 0.80))
        ]
        if dec_tgts:
            bt = max(dec_tgts, key=lambda e: _enemy_threat_score(e) + (1.0 - e.hp_pct) * 40.0)
            alts.append(ActionCandidate(kind="decapitate", dest_tile=actor.tile, target_uid=bt.uid, skill_id="actives.decapitate", prio=92.0 if has_necro_vis else 84.0))

    # 7. `Rotation` Rescue / DPS Yield
    rot_sk = actor.skills.get("actives.rotation")
    if rot_sk is not None and not actor.is_rooted and _can_afford_basic(b, actor, rot_sk)[0]:
        best_rot_al, best_rot_sc = None, 0.0
        for d in range(6):
            nb = int(b.neighbors[actor.tile, d])
            if nb < 0 or b.occ_actor[nb] < 0 or abs(int(b.levels[nb]) - int(b.levels[actor.tile])) > 1:
                continue
            al = b.actors[b.occ_actor[nb]]
            if not al.alive or al.side != actor.side or al.is_rooted or al.imm_kb:
                continue
            az = b.zoc_count_at(nb, al.side)
            sc_r = 0.0
            if my_zoc == 0 and az >= 1 and (al.hp_pct < 0.60 or al.is_armed_ranged or "isChief" in al.flags):
                sc_r = 90.0 + (1.0 - al.hp_pct) * 30.0
            elif my_zoc >= 1 and az == 0 and actor.hp_pct < 0.55 and al.hp_pct >= 0.70 and not al.is_armed_ranged:
                sc_r = 88.0
            if sc_r > best_rot_sc:
                best_rot_sc = sc_r
                best_rot_al = al
        if best_rot_al is not None:
            alts.append(ActionCandidate(kind="rotation_syn", dest_tile=best_rot_al.tile, target_uid=best_rot_al.uid, skill_id="actives.rotation", prio=best_rot_sc))

    # 8. Explicit `Wait` (for focus-fire ordering / counter-charge / Wait->Recover)
    if (
        not actor.wait_spent
        and g75_kind != "wait"
        and "perk.rf_decisive" not in actor.perks
        and not ("isChief" in actor.flags and b.round >= 3 and not b.can_use_recover(actor))
        and any(b.actors[q].alive and not b.actors[q].is_turn_done and q != actor.uid for q in b.turn_queue)
    ):
        min_ed = min(b.tile_dist(actor.tile, e.tile) for e in vis_enemies)
        w_prio = 65.0
        if b.round <= 3 and min_ed >= 3:
            w_prio = 82.0
        elif my_zoc == 0 and actor.fat >= int(actor.fat_max * 0.50) and b.can_use_recover(actor):
            w_prio = 78.0
        alts.append(ActionCandidate(kind="wait", dest_tile=actor.tile, prio=w_prio))

    alts.sort(key=lambda c: c.prio, reverse=True)
    seen_sigs = {cands[0].signature()}
    for ac in alts:
        sg = ac.signature()
        if sg not in seen_sigs:
            seen_sigs.add(sg)
            cands.append(ac)
            if len(cands) >= max_candidates:
                break
    return cands


# ======================================================================================
# Coordinated Multi-Unit Tactical Regimes (100% Public Obs, Zero Camp-Name Hardcoding!)
# ======================================================================================
REGIME_DEFAULT = "R0_gen75_default"
REGIME_COVER_SCREEN = "R1_cover_screen"
REGIME_AGGRESSIVE_HVT = "R2_aggressive_hvt"
REGIME_COUNTER_CONTROL = "R3_counter_control"
ALL_REGIMES = (REGIME_DEFAULT, REGIME_COVER_SCREEN, REGIME_AGGRESSIVE_HVT, REGIME_COUNTER_CONTROL)


class CoordinatedRegimePolicy(CrownJewelsAutopilotPolicy):
    """Coordinated Team-Level Tactical Regime overlay on top of Gen 75 (strictly public, faction-agnostic).

    Used as the multi-unit macro action space for Hierarchical CRN Search:
      - `R0_gen75_default`: Exact frozen Gen 75 behavior.
      - `R1_cover_screen`: Anti-ranged cover formation (R1-R3 unshielded 2H/DPS hide behind shield/summon
        or step back from volley kill box; Shieldbearers step in front & Shieldwall; Mentor screens with
        adjacent summon; ranged counter-snipes shooters).
      - `R2_aggressive_hvt`: Coordinated tempo push & backline caster/sniper hunt (disables passive R1-R2
        hold/wait, pushes melee/Lich forward, uses `rf_take_aim`/`aimed_shot` on exposed HVT casters &
        snipers, and `decapitate` on undead when enemy necromancer is visible).
      - `R3_counter_control`: Counter-charge `Wait` + proactive high-leverage control (`Throw Net` on
        Champions/Elites, `Strike Down`/`Knock Out` stun, `Disarm`, `Rotation` crisis rescue, `Recover`).
    """

    def __init__(
        self,
        base_params: Dict[str, float],
        regime: str = REGIME_DEFAULT,
        fast_rollout: bool = False,
        policy_version: Optional[str] = None,
    ):
        p = dict(base_params)
        if fast_rollout:
            p["g61_micro_rollout_22ply"] = 0.0
        if regime == REGIME_AGGRESSIVE_HVT:
            # Keep formation discipline intact; boost HVT sniper/flank execution & decapitate without suicidal charge
            p["flank_dps_mult"] = max(float(p.get("flank_dps_mult", 1.65)), 1.90)
            p["g65_elite_volley_focus"] = 1.0
        elif regime == REGIME_COVER_SCREEN:
            p["tank_shieldwall_deprio"] = 0.25
            p["sw_ev_threshold"] = 0.70
            p["g70_r1_shield_bait_screen"] = 1.0
        elif regime == REGIME_COUNTER_CONTROL:
            p["r1_even_wait"] = 1.0
            p["w3_outnum_polearm_sync"] = 1.0
        super().__init__(p, policy_version=policy_version)
        self.regime = regime

    def _step_turn_public(self, b: HeadlessBattle, actor: ActorState):
        if self.regime == REGIME_DEFAULT or not actor.alive or actor.ap < 2 or actor.is_summon or actor.is_pet:
            return super()._step_turn_public(b, actor)

        vis_enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
        if not vis_enemies:
            return super()._step_turn_public(b, actor)

        my_zoc = b.zoc_count_at(actor.tile, actor.side)

        # ---- Universal High-Leverage Reforged Overrides shared by non-default regimes ----
        # 1. Legal TurnStart / Wait->Recover at critical fatigue (`>= 62%`)
        if b.can_use_recover(actor) and actor.fat >= int(actor.fat_max * 0.62) and "isChief" not in actor.flags:
            if my_zoc == 0 or actor.ap >= 9:
                if b.execute_recover(actor):
                    return True

        # 2. Crisis Rotation rescue (save <50% HP engaged ally or Mentor)
        if "actives.rotation" in actor.skills and not actor.is_rooted and my_zoc == 0 and actor.hp_pct >= 0.72:
            rot_sk = actor.skills["actives.rotation"]
            if _can_afford_basic(b, actor, rot_sk)[0]:
                for d in range(6):
                    nb = int(b.neighbors[actor.tile, d])
                    if nb < 0 or b.occ_actor[nb] < 0 or abs(int(b.levels[nb]) - int(b.levels[actor.tile])) > 1:
                        continue
                    al = b.actors[b.occ_actor[nb]]
                    if al.alive and al.side == actor.side and not al.is_rooted and not al.imm_kb and not al.is_summon:
                        if b.zoc_count_at(nb, al.side) >= 1 and (al.hp_pct < 0.48 or ("isChief" in al.flags and al.hp_pct < 0.75)):
                            return execute_candidate(b, actor, ActionCandidate(kind="rotation_syn", dest_tile=nb, target_uid=al.uid, skill_id="actives.rotation"), self)

        # ---- REGIME R1: Tactical Back-Pull & Anti-Ranged Shield-Screen (general anti-volley pull) ----
        if self.regime == REGIME_COVER_SCREEN:
            e_ranged = [e for e in vis_enemies if e.is_armed_ranged and e.morale != MORALE_FLEEING]
            if b.round <= 2 and len(e_ranged) >= 2:
                # (1a) Mentor R1-R2 adjacent cover summon blocking firing line to unshielded brothers
                if "isChief" in actor.flags and (b.skel_free_left > 0 or b.zombie_free_left > 0):
                    tmpl_u = "skeleton" if b.skel_free_left > 0 else "zombie"
                    sk_s = actor.skills.get("actives.pale_summon_skeleton" if tmpl_u == "skeleton" else "actives.pale_summon_zombie")
                    if sk_s is not None and _can_afford_basic(b, actor, sk_s)[0]:
                        unsh = [u for u in b.actors if u.alive and u.side == actor.side and u.uid != actor.uid and not u.has_shield and not u.is_summon and not u.is_lich]
                        best_st, best_ss = -1, 0.0
                        for d in range(6):
                            t = int(b.neighbors[actor.tile, d])
                            if t < 0 or b.occ_actor[t] >= 0 or b.static_blocked[t] != 0 or abs(int(b.levels[t]) - int(b.levels[actor.tile])) > max(1, sk_s.max_lvl):
                                continue
                            cov = sum(1 for ua in unsh if b.tile_dist(t, ua.tile) == 1 and any(b.tile_dist(t, er.tile) < b.tile_dist(ua.tile, er.tile) for er in e_ranged))
                            m_cov = 1 if any(b.tile_dist(t, er.tile) < b.tile_dist(actor.tile, er.tile) for er in e_ranged) else 0
                            if cov > 0 or m_cov > 0:
                                ss = cov * 40.0 + m_cov * 18.0 + int(b.levels[t]) * 5.0
                                if ss > best_ss:
                                    best_ss, best_st = ss, t
                        if best_st >= 0:
                            return execute_candidate(b, actor, ActionCandidate(kind="mentor_screen_summon", dest_tile=best_st, skill_id=sk_s.id, extra=tmpl_u), self)

                # (1b) Coordinated R1 tactical pull-back: non-shielded units & backliners step 2-3 tiles BACK out of enemy
                # archer range (forcing enemy melee to sprint ahead out of ranged support!) while seeking cover/high ground.
                if (
                    b.round == 1
                    and not actor.has_shield
                    and not actor.is_lich
                    and my_zoc == 0
                    and not actor.is_rooted
                    and actor.tiles_moved_this_turn == 0
                ):
                    cur_min_r = min(b.tile_dist(actor.tile, er.tile) for er in e_ranged)
                    if cur_min_r <= 9:
                        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
                        ap_budget = max(0, actor.ap - 4) if actor.is_armed_ranged else actor.ap
                        if ap_budget >= 2:
                            best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                                actor.tile, actor.side, ap_budget, avail_fat,
                                actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                                b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                            )
                            best_t, best_sc = -1, -1e9
                            for t in np.flatnonzero(best_ap <= ap_budget).tolist():
                                if t == actor.tile or b.hazard_turns[t] > 0 or b.zoc_count_at(t, actor.side) > 0:
                                    continue
                                nr = min(b.tile_dist(t, er.tile) for er in e_ranged)
                                has_cov = any(
                                    b.neighbors[t, d] >= 0 and b.occ_actor[b.neighbors[t, d]] >= 0
                                    and b.actors[b.occ_actor[b.neighbors[t, d]]].side == actor.side
                                    and b.actors[b.occ_actor[b.neighbors[t, d]]].uid != actor.uid
                                    and any(b.tile_dist(int(b.neighbors[t, d]), er.tile) < nr for er in e_ranged)
                                    for d in range(6)
                                )
                                # Reward pulling out of bow/stalker range (>=10) or behind cover + high ground
                                sc_t = (nr - cur_min_r) * 20.0 + (32.0 if has_cov else 0.0) + (18.0 if nr >= 10 else 0.0) + int(b.levels[t]) * 6.0 - int(best_ap[t]) * 0.8
                                if nr >= cur_min_r + 2 and sc_t > best_sc:
                                    best_sc, best_t = sc_t, t
                            if best_t >= 0:
                                if b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t])):
                                    return True

                # (1c) Shieldbearers hold/pull 1 step with squad & form Shieldwall front screen!
                if actor.has_shield and my_zoc == 0 and "effects.shieldwall" not in actor.effects and actor.tiles_moved_this_turn == 0:
                    sw_sk = actor.skills.get("actives.shieldwall")
                    if sw_sk is not None and _can_afford_basic(b, actor, sw_sk)[0]:
                        cur_min_r = min(b.tile_dist(actor.tile, er.tile) for er in e_ranged)
                        if cur_min_r <= 8:
                            avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
                            mv_ap = max(0, actor.ap - sw_sk.ap)
                            if mv_ap >= 2:
                                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                                    actor.tile, actor.side, mv_ap, avail_fat,
                                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                                )
                                best_t, best_sc = actor.tile, 10.0 + int(b.levels[actor.tile]) * 6.0
                                for t in np.flatnonzero(best_ap <= mv_ap).tolist():
                                    if b.hazard_turns[t] > 0 or b.zoc_count_at(t, actor.side) > 1:
                                        continue
                                    nr = min(b.tile_dist(t, er.tile) for er in e_ranged)
                                    # Pull back 1-2 tiles with squad onto high ground while staying in front of unshielded allies
                                    sc_s = (nr - cur_min_r) * 14.0 + int(b.levels[t]) * 8.0 - int(best_ap[t])
                                    if nr >= cur_min_r + 1 and sc_s > best_sc:
                                        best_sc, best_t = sc_s, t
                                if best_t != actor.tile:
                                    if b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t])):
                                        return True
                            return execute_candidate(b, actor, ActionCandidate(kind="shieldwall", dest_tile=actor.tile, skill_id="actives.shieldwall"), self)

        # ---- REGIME R2: Aggressive Tempo Push & Backline HVT Caster/Sniper Hunt ----
        elif self.regime == REGIME_AGGRESSIVE_HVT:
            hvts = [e for e in vis_enemies if e.morale != MORALE_FLEEING and (_is_hvt_caster_or_sniper(e) or "racial.champion" in e.effects)]
            has_necro = any(e.cls == "necromancer" for e in vis_enemies)

            # (2a) Crossbow `rf_take_aim` + snipe HVT through cover!
            if actor.is_armed_ranged and my_zoc == 0 and b.has_usable_ammo(actor) and hvts:
                ta_sk = actor.skills.get("actives.rf_take_aim")
                sb_sk = actor.skills.get("actives.shoot_bolt")
                if ta_sk is not None and sb_sk is not None and "effects.rf_take_aim" not in actor.effects and actor.main is not None and actor.main.is_xbow and actor.main.is_loaded:
                    ok_ta, ap_ta, _ = _can_afford_basic(b, actor, ta_sk)
                    if ok_ta and actor.ap >= ap_ta + sb_sk.ap:
                        if any(sb_sk.min_r <= b.tile_dist(actor.tile, h.tile) <= sb_sk.max_r + max(0, int(b.levels[actor.tile]) - int(b.levels[h.tile])) for h in hvts):
                            return execute_candidate(b, actor, ActionCandidate(kind="take_aim", dest_tile=actor.tile, skill_id="actives.rf_take_aim"), self)

                # Direct shoot / aimed_shot onto HVT caster/sniper
                aim_sk = actor.skills.get("actives.aimed_shot")
                pri_sk = self._best_primary_attack_skill(actor)
                use_sk = aim_sk if (aim_sk is not None and _can_afford_basic(b, actor, aim_sk)[0] and any(h.cls in ("necromancer", "rf_banshee", "desert_stalker") for h in hvts)) else pri_sk
                if use_sk is not None and _can_afford_basic(b, actor, use_sk)[0]:
                    in_r = [
                        h for h in hvts
                        if use_sk.min_r <= b.tile_dist(actor.tile, h.tile) <= use_sk.max_r + max(0, int(b.levels[actor.tile]) - int(b.levels[h.tile]))
                        and has_line_of_sight(actor.tile, h.tile, b.eff_vision(actor.tile, h.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
                    ]
                    if in_r:
                        bt = max(in_r, key=_enemy_threat_score)
                        return execute_candidate(b, actor, ActionCandidate(kind="attack_alt", dest_tile=actor.tile, target_uid=bt.uid, skill_id=use_sk.id), self)

                # Step 1-2 safe tiles into shooting range of an exposed HVT caster/sniper!
                if pri_sk is not None and actor.tiles_moved_this_turn == 0 and not actor.is_rooted:
                    avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
                    best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                        actor.tile, actor.side, max(0, actor.ap - pri_sk.ap), avail_fat,
                        actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                        b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                    )
                    best_t, best_sc = -1, -1e9
                    for t in np.flatnonzero(best_ap <= max(0, actor.ap - pri_sk.ap)).tolist():
                        if t == actor.tile or b.hazard_turns[t] > 0 or b.zoc_count_at(t, actor.side) > 0:
                            continue
                        for h in hvts:
                            dn = b.tile_dist(t, h.tile)
                            if pri_sk.min_r <= dn <= pri_sk.max_r + max(0, int(b.levels[t]) - int(b.levels[h.tile])):
                                sc_r = _enemy_threat_score(h) + int(b.levels[t]) * 8.0 - int(best_ap[t]) * 2.0
                                if sc_r > best_sc:
                                    best_sc, best_t = sc_r, t
                    if best_t >= 0:
                        if b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t])):
                            return True

            # (2b) Cleaver `actives.decapitate` against wounded undead when Necromancer is alive!
            dec_sk = actor.skills.get("actives.decapitate")
            if has_necro and dec_sk is not None and _can_afford_basic(b, actor, dec_sk)[0]:
                dec_tgts = [
                    e for e in vis_enemies
                    if "undead" in e.flags and "skeleton" not in e.flags and e.hp_pct <= 0.72
                    and dec_sk.min_r <= b.tile_dist(actor.tile, e.tile) <= dec_sk.max_r
                    and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= dec_sk.max_lvl
                ]
                if dec_tgts:
                    bt = max(dec_tgts, key=lambda e: _enemy_threat_score(e) + (1.0 - e.hp_pct) * 45.0)
                    return execute_candidate(b, actor, ActionCandidate(kind="decapitate", dest_tile=actor.tile, target_uid=bt.uid, skill_id="actives.decapitate"), self)

        # ---- REGIME R3: Counter-Charge Wait & High-Leverage Control Lock ----
        elif self.regime == REGIME_COUNTER_CONTROL:
            # (3a) Proactive Throw Net (equipped or bag) onto unrooted Champions / high-threat elites!
            net_tgts = [
                e for e in vis_enemies
                if e.morale != MORALE_FLEEING and not e.is_rooted and not e.imm_root
                and 1 <= b.tile_dist(actor.tile, e.tile) <= 2
                and _is_high_threat_enemy(e) and not e.is_armed_ranged
            ]
            if net_tgts:
                bt = max(net_tgts, key=_enemy_threat_score)
                if "actives.throw_net" in actor.skills and _can_afford_basic(b, actor, actor.skills["actives.throw_net"])[0]:
                    return execute_candidate(b, actor, ActionCandidate(kind="qh_net", dest_tile=actor.tile, target_uid=bt.uid, skill_id="actives.throw_net", bag_idx=-1), self)
                net_bi = next((i for i, bi in enumerate(actor.bag) if bi.id in ("tool.throwing_net", "tool.reinforced_throwing_net")), -1)
                if net_bi >= 0:
                    sw_ap = _swap_ap_for_bag_item(actor, net_bi)
                    if actor.ap >= sw_ap + 5 and (not actor.uses_fatigue() or actor.fat + 15 <= actor.fat_max):
                        return execute_candidate(b, actor, ActionCandidate(kind="qh_net", dest_tile=actor.tile, target_uid=bt.uid, skill_id="actives.throw_net", bag_idx=net_bi), self)

            # (3b) Proactive Stun (`strike_down` / `knock_out`) or Whip `disarm` on high-threat melee
            for st_id in ("actives.strike_down", "actives.knock_out", "actives.disarm"):
                sk_c = actor.skills.get(st_id)
                if sk_c is None or not _can_afford_basic(b, actor, sk_c)[0]:
                    continue
                tgts = [
                    e for e in vis_enemies
                    if e.morale != MORALE_FLEEING and _is_high_threat_enemy(e) and not e.is_armed_ranged
                    and not e.is_stunned and e.disarm_turns == 0 and "effects.indomitable" not in e.effects
                    and (not e.imm_disarm if st_id == "actives.disarm" else not e.imm_stun)
                    and sk_c.min_r <= b.tile_dist(actor.tile, e.tile) <= sk_c.max_r
                    and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= sk_c.max_lvl
                ]
                if tgts:
                    bt = max(tgts, key=_enemy_threat_score)
                    kind_c = "disarm" if st_id == "actives.disarm" else "stun"
                    return execute_candidate(b, actor, ActionCandidate(kind=kind_c, dest_tile=actor.tile, target_uid=bt.uid, skill_id=st_id), self)

            # (3c) Disciplined R1-R2 counter-charge `Wait` for unengaged heavy melee DPS (`is_2h` or heavy armor >= 140)
            # when enemies are 3..5 tiles out (protects 2H Mace/Hammer & Orc Cleaver without hurting Track C early militia!)
            if (
                b.round <= 2
                and not actor.wait_spent
                and my_zoc == 0
                and not actor.is_armed_ranged
                and actor.main is not None
                and (actor.main.is_2h or actor.body_armor_max >= 140 or "perk.battle_forged" in actor.perks)
                and "isChief" not in actor.flags
                and not actor.has_shield
                and "perk.rf_decisive" not in actor.perks
                and any(b.actors[q].alive and not b.actors[q].is_turn_done and q != actor.uid for q in b.turn_queue)
            ):
                min_ed = min(b.tile_dist(actor.tile, e.tile) for e in vis_enemies)
                if 3 <= min_ed <= 5:
                    return "WAIT"

        return super()._step_turn_public(b, actor)


# ======================================================================================
# Synchronized CRN Rollout Engine & Evaluation
# ======================================================================================
def eval_horizon_state(b: HeadlessBattle) -> float:
    """Perspective-symmetric dense board evaluation for short-horizon CRN screening."""
    ended, winner = b.is_battle_over()
    init_slice = b.actors[: b.init_actor_count]
    p_init = [a for a in init_slice if a.side == 0 and not a.is_summon and not a.is_lich and not a.is_non_combatant]
    e_init = [a for a in init_slice if a.side == 1 and not a.is_summon and not a.is_lich and not a.is_non_combatant]

    p_core_dead = 0.0
    chief_alive = 0
    for a in p_init:
        if a.alive:
            if "isChief" in a.flags:
                chief_alive = 1
        else:
            p_core_dead += 2.0 if "isChief" in a.flags else (0.70 if "undead" in a.flags else (1.25 if a.has_shield else 1.10))

    e_killed = sum(1 for a in e_init if not a.alive)
    e_killed_frac = e_killed / float(max(1, len(e_init)))
    p_vit_s = max(1, sum(a.hp_max + a.body_armor_max + a.head_armor_max for a in p_init))
    p_vit_r = sum(a.hp + a.body_armor + a.head_armor for a in p_init if a.alive)
    e_vit_s = max(1, sum(a.hp_max + a.body_armor_max + a.head_armor_max for a in e_init))
    e_vit_r = sum(a.hp + a.body_armor + a.head_armor for a in e_init if a.alive)

    if ended:
        if winner == 0:
            return 220.0 - p_core_dead * 20.0 + chief_alive * 28.0 + (p_vit_r / float(p_vit_s)) * 22.0
        if winner == 2:
            return -20.0 - p_core_dead * 10.0 + e_killed_frac * 25.0
        return -220.0 - p_core_dead * 12.0 + e_killed_frac * 40.0 + (1.0 - e_vit_r / float(e_vit_s)) * 15.0

    sc = 0.0
    for a in b.actors:
        if a.is_non_combatant:
            continue
        if not a.alive:
            if a.side == 0 and not a.is_summon:
                sc -= 68.0 if "isChief" in a.flags else (14.0 if (a.is_lich and b.oath == 1) else 34.0)
            elif a.side == 1 and not a.is_summon:
                sc += 42.0 if _is_high_threat_enemy(a) else 26.0
            continue
        ehp = a.hp * 0.50 + (a.body_armor + a.head_armor * 0.5) * 0.14
        if a.side == 0:
            w = 1.85 if "isChief" in a.flags else (0.36 if a.is_summon else (0.95 if a.is_lich else (1.35 if a.is_armed_ranged else (1.28 if not a.has_shield else 1.10))))
            m_m = 0.40 if a.morale == MORALE_FLEEING else (0.75 if a.morale == 1 else 1.0)
            sc += ehp * w * m_m * 0.25
        else:
            w_e = 1.45 if _is_high_threat_enemy(a) else 1.0
            m_m = 0.30 if a.morale == MORALE_FLEEING else (0.68 if a.morale == 1 else 1.0)
            ctrl_m = 0.78 if (a.is_stunned or a.disarm_turns > 0 or a.is_rooted) else 1.0
            sc -= ehp * w_e * m_m * ctrl_m * 0.25
    return sc


_ENDGAME_CASTER_CLS = frozenset((
    "necromancer", "rf_banshee", "ghost", "skeleton_priest",
    "goblin_shaman", "goblin_overseer", "desert_stalker",
))
_ENDGAME_ELITE_CLS = frozenset((
    "necromancer", "executioner", "desert_devil", "nomad_leader",
    "rf_zombie_hero", "rf_zombie_hero_bodyguard", "unhold", "knight",
    "rf_knight_anointed", "orc_warlord", "orc_berserker",
    "barbarian_champion", "swordmaster", "hedge_knight",
))


def endgame_unit_weight(a: ActorState) -> float:
    """Strictly symmetric role weight w_i aligned 1:1 with Rust `combat.rs::endgame_unit_weight`."""
    if "isChief" in a.flags:
        return 2.0
    is_2h = bool(a.main is not None and a.main.is_2h)
    cls_l = str(a.cls).lower()
    is_caster = cls_l in _ENDGAME_CASTER_CLS
    is_elite = (
        "racial.champion" in a.effects
        or "unhold" in cls_l
        or "lindwurm" in cls_l
        or "schrat" in cls_l
        or cls_l in _ENDGAME_ELITE_CLS
    )
    if ("actives.rally_the_troops" in a.skills) or a.is_armed_ranged or is_2h or is_elite or is_caster:
        return 1.3
    if a.has_shield or getattr(a, "r1_sh_mdef", 0) > 0:
        return 0.8
    return 1.0


def eval_endgame_state(b: HeadlessBattle) -> float:
    """Gen 82 Ironman strictly zero-sum normalized symmetric terminal outcome Q_sym (1:1 with Rust `combat.rs::eval_endgame_score`)."""
    ended, winner = b.is_battle_over()
    init_slice = b.actors[: b.init_actor_count]
    p_w_init = 0.0
    p_w_alive = 0.0
    e_w_init = 0.0
    e_w_alive = 0.0
    p_vit_s = 0.0
    p_vit_r = 0.0
    e_vit_s = 0.0
    e_vit_r = 0.0
    chief_alive_p = 0.0
    chief_alive_e = 0.0

    for a in init_slice:
        if a.is_summon or a.is_lich or a.is_non_combatant:
            continue
        w = endgame_unit_weight(a)
        max_v = float(max(1, max(0, a.hp_max) + max(0, a.body_armor_max) + max(0, a.head_armor_max)))
        cur_v = float(max(0, a.hp) + max(0, a.body_armor) + max(0, a.head_armor)) if a.alive else 0.0
        if a.side == 0:
            p_w_init += w
            p_vit_s += max_v
            p_vit_r += cur_v
            if a.alive:
                p_w_alive += w
                if "isChief" in a.flags:
                    chief_alive_p = 1.0
        else:
            e_w_init += w
            e_vit_s += max_v
            e_vit_r += cur_v
            if a.alive:
                e_w_alive += w
                if "isChief" in a.flags:
                    chief_alive_e = 1.0

    s_p = p_w_alive / max(1.0, p_w_init)
    s_e = e_w_alive / max(1.0, e_w_init)
    vit_p = (p_vit_r / p_vit_s) if p_vit_s > 0.0 else 0.0
    vit_e = (e_vit_r / e_vit_s) if e_vit_s > 0.0 else 0.0
    win_pts = 145.0 if (ended and winner == 0) else (-145.0 if (ended and winner == 1) else 0.0)
    return win_pts + 130.0 * (s_p - s_e) + 30.0 * (vit_p - vit_e) + 25.0 * (chief_alive_p - chief_alive_e)


def _sync_crn_actor_seed(b: HeadlessBattle, sync_seed: int, actor: ActorState):
    """Synchronize per-actor RNG deterministically so divergent action lengths never desync other units' rolls."""
    s = (sync_seed ^ (b.round * 1000003) ^ (actor.uid * 9176) ^ (int(actor.wait_spent) * 31337)) & 0x7FFFFFFF
    b.rng.seed(s)
    b.ai_rng.seed((s * 2654435761 + 12345) & 0x7FFFFFFF)


def _advance_rollout(
    b: HeadlessBattle,
    root_uid: int,
    root_res: Any,
    p_pol: CrownJewelsAutopilotPolicy,
    e_pol: Any,
    max_horizon_rounds: int,
    max_plies: int,
    endgame: bool = False,
    sync_seed: int = 0,
) -> float:
    """Finish root actor's turn after applying candidate, then play out with exact `on_actor_turn_end` physics."""
    root = b.actors[root_uid]
    if root_res == "WAIT":
        b.wait_actor_turn(root)
    elif root_res in ("HOLD_END", "END") or not root_res:
        if root.can_second_wind_wait():
            b.wait_actor_turn(root)
        else:
            root.is_turn_done = True
    elif root.alive and not root.is_turn_done and root.can_continue_turn():
        safety = 0
        did_wait_root = False
        while root.alive and not root.is_turn_done and root.can_continue_turn() and safety < 8:
            safety += 1
            ended, _ = b.is_battle_over()
            if ended:
                break
            if root.ap < 2 and root.can_second_wind_wait():
                b.wait_actor_turn(root)
                did_wait_root = True
                break
            r2 = p_pol.step_turn(b, root)
            if r2 == "WAIT":
                b.wait_actor_turn(root)
                did_wait_root = True
                break
            elif r2 in ("HOLD_END", "END") or not r2:
                if root.can_second_wind_wait():
                    b.wait_actor_turn(root)
                    did_wait_root = True
                else:
                    root.is_turn_done = True
                break
        if not did_wait_root and root.alive and not root.is_turn_done:
            root.is_turn_done = True
    if root.alive and root.is_turn_done:
        b.on_actor_turn_end(root)

    target_round = 32 if endgame else min(32, b.round + max(1, max_horizon_rounds))
    plies = 0
    b.player_policy = p_pol
    enemy_is_crown = hasattr(e_pol, "_should_r1_phase1_wait")

    while b.round <= target_round and (endgame or plies < max_plies):
        ended, _ = b.is_battle_over()
        if ended:
            break
        if not b.turn_queue:
            if b.round >= target_round:
                break
            if sync_seed:
                b.rng.seed((sync_seed ^ ((b.round + 1) * 1000003) ^ 0x5A5A5A) & 0x7FFFFFFF)
            b.start_new_round()
            continue

        while b.turn_queue and (endgame or plies < max_plies):
            ended, _ = b.is_battle_over()
            if ended:
                break
            uid = b.turn_queue.pop(0)
            actor = b.actors[uid]
            if not actor.alive or actor.is_turn_done:
                continue
            plies += 1
            if sync_seed:
                _sync_crn_actor_seed(b, sync_seed, actor)
            if not actor.wait_spent:
                if not b.on_actor_turn_start(actor):
                    continue
            has_pale_animal_sm = hasattr(p_pol, "step_pale_animal_or_lich")
            is_pale_undead_or_lich = actor.is_lich or (actor.faction == 2 and "undead" in actor.flags)
            is_auto = actor.side == 0 and (actor.faction == 1 or (is_pale_undead_or_lich and has_pale_animal_sm))
            pol = p_pol if is_auto else e_pol
            flip_persp = (actor.side == 1) and enemy_is_crown
            slot_start_ap = actor.ap
            slot_start_mv = actor.tiles_moved_this_turn
            if flip_persp:
                b._flip_mirror_perspective(e_pol)
            try:
                safety = 0
                did_wait_s = False
                while actor.alive and not actor.is_turn_done and actor.can_continue_turn() and safety < 10:
                    safety += 1
                    ended, _ = b.is_battle_over()
                    if ended:
                        break
                    if actor.ap < 2 and actor.can_second_wind_wait():
                        b.wait_actor_turn(actor)
                        did_wait_s = True
                        break
                    r_act = pol.step_turn(b, actor)
                    if r_act == "WAIT":
                        b.wait_actor_turn(actor)
                        did_wait_s = True
                        break
                    elif r_act == "HOLD_END":
                        if actor.can_second_wind_wait():
                            b.wait_actor_turn(actor)
                            did_wait_s = True
                        else:
                            actor.is_turn_done = True
                        break
                    elif r_act == "END" or not r_act:
                        if actor.can_second_wind_wait():
                            b.wait_actor_turn(actor)
                            did_wait_s = True
                            break
                        if (
                            safety == 1
                            and not actor.wait_spent
                            and actor.ap == slot_start_ap
                            and actor.tiles_moved_this_turn == slot_start_mv
                            and "perk.rf_decisive" not in actor.perks
                            and any(b.actors[q].alive and not b.actors[q].is_turn_done for q in b.turn_queue)
                        ):
                            b.wait_actor_turn(actor)
                            did_wait_s = True
                        else:
                            actor.is_turn_done = True
                        break
                if not did_wait_s and actor.alive and not actor.is_turn_done:
                    actor.is_turn_done = True
            finally:
                if flip_persp:
                    b._flip_mirror_perspective(p_pol)
            if actor.alive and actor.is_turn_done:
                b.on_actor_turn_end(actor)

    return eval_endgame_state(b) if endgame else eval_horizon_state(b)


class OfflineCRNSearchPolicy(CrownJewelsAutopilotPolicy):
    """Two-Tier Hierarchical Offline CRN Counterfactual Searcher (Phase B.3 Expert Iteration Teacher).

    Tier 1 (Macro Coordinated Regime CRN at Round 1, 2, 4 — 3 nodes/battle):
      Evaluates 4 coherent, faction-agnostic, publicly observable team regimes (`R0..R3`) using
      synchronized CRN full-game rollouts (`n_full` timelines) on identical public belief worlds.
      Switches away from `R0 (Gen 75)` only when statistical superiority clears `(accept_margin, pos_cnt, t_stat)`.

    Tier 2 (Surgical Micro-CRN at High-Leverage Unit Triggers):
      Triggers ONLY on high-leverage individual decisions (crisis `<55% HP` rescue, Berserk post-kill
      follow-up, high-fatigue legal `Recover`, high-value `Throw Net`/`Stun`/`Disarm`/`Decapitate`/`Take Aim`).
      Candidate 0 executes the EXACT active policy (never crippled!), and alternatives must clear
      synchronized-CRN Level-1 + adaptive Level-2 statistical confirmation.
    """

    def __init__(
        self,
        params: Dict[str, float],
        n_fast: int = 3,
        n_full: int = 6,
        horizon_rounds: int = 1,
        max_candidates: int = 4,
        accept_margin: float = 12.0,
        l1_promote_margin: float = 2.5,
        search_max_round: int = 8,
        log_divergences: bool = False,
        enemy_rollout_is_crown: bool = False,
        enable_macro_regime: bool = True,
        enable_micro_search: bool = True,
        policy_version: Optional[str] = None,
    ):
        super().__init__(params, policy_version=policy_version)
        self.params_orig = dict(params)
        self.n_fast = max(1, int(n_fast))
        self.n_full = max(1, int(n_full))
        self.horizon_rounds = max(1, int(horizon_rounds))
        self.max_candidates = max(2, int(max_candidates))
        self.accept_margin = float(accept_margin)
        self.l1_promote_margin = float(l1_promote_margin)
        self.search_max_round = int(search_max_round)
        self.log_divergences = bool(log_divergences)
        self.enemy_rollout_is_crown = bool(enemy_rollout_is_crown)
        self.enable_macro_regime = bool(enable_macro_regime)
        self.enable_micro_search = bool(enable_micro_search)

        # Exact active regime policies (real Gen 75 / Gen 82 parity for execution!) + fast rollout clones
        self._regime_exec: Dict[str, CoordinatedRegimePolicy] = {
            rg: CoordinatedRegimePolicy(params, regime=rg, fast_rollout=False, policy_version=policy_version)
            for rg in ALL_REGIMES
        }
        self._regime_roll: Dict[str, CoordinatedRegimePolicy] = {
            rg: CoordinatedRegimePolicy(params, regime=rg, fast_rollout=True, policy_version=policy_version)
            for rg in ALL_REGIMES
        }
        self._base_pol = self._regime_exec[REGIME_DEFAULT]
        self._rollout_e_pol = self._regime_roll[REGIME_DEFAULT] if enemy_rollout_is_crown else VanillaReforgedPolicy()

        self.active_regime: str = REGIME_DEFAULT
        self._macro_decided_rounds: set = set()
        self._r1_had_undisc: bool = False
        self._searched_segments: set = set()
        self.search_nodes: int = 0
        self.l2_promotions: int = 0
        self.divergences_taken: int = 0
        self.divergence_log: List[dict] = []

    def _run_macro_regime_search(self, b: HeadlessBattle, actor: ActorState):
        """Tier 1: Unbiased synchronized-CRN evaluation of all 4 coordinated team regimes (`R0..R3`)."""
        vis_enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
        if len(vis_enemies) <= 1:
            return
        self.search_nodes += 1
        vis_q_cnt = sum(1 for q in b.turn_queue if b.actors[q].alive and not b.actors[q].is_turn_done)
        base_seed = zlib.crc32(
            f"crn_macro:{b.seed}:{b.round}:{actor.uid}:{vis_q_cnt}".encode("utf-8")
        ) & 0x7FFFFFFF

        # Evaluate all 4 regimes over identical synchronized-CRN public belief worlds (`n_tot = max(4, n_full)`)
        n_s1 = min(4, max(2, self.n_full // 2))
        n_tot = max(n_s1, self.n_full)
        scores_by_rg: Dict[str, List[float]] = {rg: [] for rg in ALL_REGIMES}

        def _eval_rg_on_seed(rg: str, pair_idx: int) -> float:
            rs = (base_seed + 50021 + pair_idx * 104729) & 0x7FFFFFFF
            cl = b.clone_for_public_search(rng_seed=rs, ai_rng_seed=rs * 2654435761 + 12345, sample_fog_belief=True)
            a_cl = cl.actors[actor.uid]
            _sync_crn_actor_seed(cl, rs, a_cl)
            p_exec = self._regime_exec[rg]
            p_roll = self._regime_roll[rg]
            res_root = p_exec._step_turn_public(cl, a_cl)
            return _advance_rollout(
                cl, actor.uid, res_root, p_roll, self._rollout_e_pol,
                max_horizon_rounds=32, max_plies=9999, endgame=True, sync_seed=rs,
            )

        for r_i in range(n_s1):
            for rg in ALL_REGIMES:
                scores_by_rg[rg].append(_eval_rg_on_seed(rg, r_i))

        mean_s1 = {rg: sum(v) / float(len(v)) for rg, v in scores_by_rg.items()}
        # Promote Top-2 regimes (always keeping current active regime in top-2 for paired CRN comparison)
        ranked_s1 = sorted(ALL_REGIMES, key=lambda rg: mean_s1[rg], reverse=True)
        top2 = [ranked_s1[0]]
        if self.active_regime in top2:
            top2.append(ranked_s1[1])
        else:
            top2.append(self.active_regime)

        for r_i in range(n_s1, n_tot):
            for rg in top2:
                scores_by_rg[rg].append(_eval_rg_on_seed(rg, r_i))

        mean_final = {rg: sum(scores_by_rg[rg]) / float(len(scores_by_rg[rg])) for rg in top2}
        cand_rg = top2[0] if top2[0] != self.active_regime else top2[1]
        cur_rg = self.active_regime
        delta_q = mean_final[cand_rg] - mean_final[cur_rg]
        l2_pair = (mean_final[cur_rg], mean_final[cand_rg])

        # Unbiased argmax with small anti-jitter hysteresis (`accept_margin`, default 3.0)
        chosen_rg = cand_rg if delta_q >= self.accept_margin else cur_rg

        if chosen_rg != self.active_regime:
            self.active_regime = chosen_rg
            self.divergences_taken += 1
            if self.log_divergences:
                self.divergence_log.append({
                    "snap": b.snap_key,
                    "seed": b.seed,
                    "round": b.round,
                    "actor_cls": f"TEAM_MACRO({actor.cls})",
                    "actor_mh": actor.main.id if actor.main else "none",
                    "actor_hp_pct": round(actor.hp_pct, 2),
                    "actor_fat_pct": round(actor.fat / float(max(1, actor.fat_max)), 2),
                    "chosen_kind": f"macro:{chosen_rg}",
                    "skill_id": chosen_rg,
                    "dest_tile": actor.tile,
                    "target_cls": "team",
                    "l1_scores": [round(mean_s1[rg], 2) for rg in ALL_REGIMES],
                    "l2_pair": [round(l2_pair[0], 2), round(l2_pair[1], 2)],
                    "delta_q": round(delta_q, 2),
                })

    def _is_surgical_micro_trigger(self, b: HeadlessBattle, actor: ActorState) -> bool:
        """Tier 2 triggers ONLY on high-leverage individual tactical moments (Berserk / Crisis / High-Fatigue)."""
        if not self.enable_micro_search or b.round > self.search_max_round:
            return False
        if actor.is_summon or actor.is_pet or "isChief" in actor.flags:
            return False
        seg_key = (b.round, actor.uid, int(actor.wait_spent), int(actor.berserk_spent_this_turn))
        if seg_key in self._searched_segments:
            return False
        vis_enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING]
        if len(vis_enemies) <= 2:
            return False
        if actor.berserk_spent_this_turn and actor.ap >= 4:
            return True
        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        if my_zoc >= 1 and actor.hp_pct < 0.48:
            return True
        if b.can_use_recover(actor) and actor.fat >= int(actor.fat_max * 0.60):
            return True
        return False

    def _step_turn_public(self, b: HeadlessBattle, actor: ActorState):
        # Tier 1: Coordinated Team Regime CRN at Round 1 (and Round 2 if R1 still had fogged enemies!)
        if (
            self.enable_macro_regime
            and not actor.is_summon
            and not actor.is_pet
            and b.round not in self._macro_decided_rounds
        ):
            p_side = getattr(b, "_active_persp_side", 0)
            if b.round == 1:
                self._macro_decided_rounds.add(1)
                self._r1_had_undisc = bool(b.pub_has_undisc.get(p_side, False))
                self._run_macro_regime_search(b, actor)
            elif b.round == 2 and self._r1_had_undisc:
                self._macro_decided_rounds.add(2)
                self._run_macro_regime_search(b, actor)

        active_exec = self._regime_exec[self.active_regime]
        active_roll = self._regime_roll[self.active_regime]

        # Tier 2: Surgical Micro-CRN ONLY at genuine high-leverage triggers
        if not self._is_surgical_micro_trigger(b, actor):
            return active_exec._step_turn_public(b, actor)

        seg_key = (b.round, actor.uid, int(actor.wait_spent), int(actor.berserk_spent_this_turn))
        self._searched_segments.add(seg_key)

        cands = generate_legal_candidates(b, actor, active_exec, max_candidates=self.max_candidates)
        if len(cands) <= 1:
            return active_exec._step_turn_public(b, actor)

        self.search_nodes += 1
        vis_q_cnt = sum(1 for q in b.turn_queue if b.actors[q].alive and not b.actors[q].is_turn_done)
        base_seed = zlib.crc32(
            f"crn_micro:{b.seed}:{b.round}:{actor.uid}:{actor.ap}:{actor.tiles_moved_this_turn}:{vis_q_cnt}".encode("utf-8")
        ) & 0x7FFFFFFF

        # Level 1: Fast 1-round synchronized-CRN screening (Cand 0 executes REAL `active_exec`!)
        l1_max_plies = 28 if self.horizon_rounds <= 1 else 44
        l1_per_cand: List[List[float]] = []
        l1_scores: List[float] = []
        for cand in cands:
            vals: List[float] = []
            for r_i in range(self.n_fast):
                rs = (base_seed + r_i * 7919) & 0x7FFFFFFF
                cl = b.clone_for_public_search(rng_seed=rs, ai_rng_seed=rs * 2654435761 + 12345, sample_fog_belief=True)
                a_cl = cl.actors[actor.uid]
                _sync_crn_actor_seed(cl, rs, a_cl)
                res_root = execute_candidate(cl, a_cl, cand, active_exec)
                vals.append(
                    _advance_rollout(
                        cl, actor.uid, res_root, active_roll, self._rollout_e_pol,
                        max_horizon_rounds=self.horizon_rounds, max_plies=l1_max_plies, endgame=False, sync_seed=rs,
                    )
                )
            l1_per_cand.append(vals)
            l1_scores.append(sum(vals) / float(self.n_fast))

        best_alt_idx = max(range(1, len(cands)), key=lambda i: l1_scores[i])
        l1_diffs = [l1_per_cand[best_alt_idx][r_i] - l1_per_cand[0][r_i] for r_i in range(self.n_fast)]
        best_alt_l1_gap = sum(l1_diffs) / float(self.n_fast)

        chosen_idx = 0
        delta_q_final = best_alt_l1_gap
        l2_scores: Optional[Tuple[float, float]] = None

        if best_alt_l1_gap > self.l1_promote_margin and min(l1_diffs) > -10.0:
            self.l2_promotions += 1
            n_stage_a = min(2, self.n_full)
            n_confirm = max(self.n_full, 6) if self.n_full >= 2 else self.n_full
            q0_list: List[float] = []
            q1_list: List[float] = []
            l2_diffs: List[float] = []

            def _eval_l2_pair(pair_idx: int):
                rs = (base_seed + 100003 + pair_idx * 104729) & 0x7FFFFFFF
                cl0 = b.clone_for_public_search(rng_seed=rs, ai_rng_seed=rs * 2654435761 + 12345, sample_fog_belief=True)
                a0 = cl0.actors[actor.uid]
                _sync_crn_actor_seed(cl0, rs, a0)
                res0 = execute_candidate(cl0, a0, cands[0], active_exec)
                v0 = _advance_rollout(
                    cl0, actor.uid, res0, active_roll, self._rollout_e_pol,
                    max_horizon_rounds=32, max_plies=9999, endgame=True, sync_seed=rs,
                )

                cl1 = b.clone_for_public_search(rng_seed=rs, ai_rng_seed=rs * 2654435761 + 12345, sample_fog_belief=True)
                a1 = cl1.actors[actor.uid]
                _sync_crn_actor_seed(cl1, rs, a1)
                res1 = execute_candidate(cl1, a1, cands[best_alt_idx], active_exec)
                v1 = _advance_rollout(
                    cl1, actor.uid, res1, active_roll, self._rollout_e_pol,
                    max_horizon_rounds=32, max_plies=9999, endgame=True, sync_seed=rs,
                )
                q0_list.append(v0)
                q1_list.append(v1)
                l2_diffs.append(v1 - v0)

            for r_i in range(n_stage_a):
                _eval_l2_pair(r_i)

            early_mean = sum(l2_diffs) / float(len(l2_diffs))
            if early_mean >= self.accept_margin * 0.5 and min(l2_diffs) > -12.0:
                for r_i in range(n_stage_a, n_confirm):
                    _eval_l2_pair(r_i)

            n_eval = len(l2_diffs)
            q0_avg = sum(q0_list) / float(n_eval)
            q1_avg = sum(q1_list) / float(n_eval)
            l2_scores = (q0_avg, q1_avg)
            delta_q_final = q1_avg - q0_avg

            if n_eval >= 4:
                pos_cnt = sum(1 for d in l2_diffs if d > 2.0)
                neg_cnt = sum(1 for d in l2_diffs if d < -10.0)
                var_d = sum((d - delta_q_final) ** 2 for d in l2_diffs) / float(max(1, n_eval - 1))
                t_stat = (delta_q_final / math.sqrt(var_d / n_eval)) if var_d > 1e-9 else (10.0 if delta_q_final > 0 else 0.0)
                req_pos = int(math.ceil(n_eval * 0.65))
                if delta_q_final >= self.accept_margin and pos_cnt >= req_pos and neg_cnt <= 1 and t_stat >= 1.65:
                    chosen_idx = best_alt_idx
            else:
                if delta_q_final >= self.accept_margin and min(l2_diffs) > -5.0:
                    chosen_idx = best_alt_idx

        if chosen_idx != 0:
            self.divergences_taken += 1
            if self.log_divergences:
                c_pick = cands[chosen_idx]
                tgt_cls = b.actors[c_pick.target_uid].cls if (0 <= c_pick.target_uid < len(b.actors)) else "none"
                self.divergence_log.append({
                    "snap": b.snap_key,
                    "seed": b.seed,
                    "round": b.round,
                    "actor_cls": actor.cls,
                    "actor_mh": actor.main.id if actor.main else "none",
                    "actor_hp_pct": round(actor.hp_pct, 2),
                    "actor_fat_pct": round(actor.fat / float(max(1, actor.fat_max)), 2),
                    "chosen_kind": c_pick.kind,
                    "skill_id": c_pick.skill_id,
                    "dest_tile": c_pick.dest_tile,
                    "target_cls": tgt_cls,
                    "l1_scores": [round(x, 2) for x in l1_scores],
                    "l2_pair": [round(l2_scores[0], 2), round(l2_scores[1], 2)] if l2_scores else None,
                    "delta_q": round(delta_q_final, 2),
                })

        return execute_candidate(b, actor, cands[chosen_idx], active_exec)
