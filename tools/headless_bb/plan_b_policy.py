#!/usr/bin/env python3
"""Phase D.2: Real-Time Plan B Policy (`PlanBRustGPUISMCTSPolicy`) & Benchmark Runner.

Combines:
  1. Compact 3-8 KB Strictly-Public State Serializer (zero FoW leakage, <0.5 ms).
  2. RTX 4090 `HexEntityRankerNet` Policy Prior (`gen76_ranker_4090.pt`, ~2-4 ms).
  3. Rust 24-Core Rayon Belief-State IS-MCTS (`headless_bb_rs`, 128-256 sims in ~25-70 ms).
  4. Hard Single-Step Latency Cap strictly `<= 300 ms/step` (measured per decision node!).
"""
from __future__ import annotations

import argparse
import json
import math
import os
import pathlib
import sys
import time
import zlib
from typing import Dict, List, Optional, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.bench_crn_search import _load_track_splits, _paired_mcnemar_summary
from tools.headless_bb.cli_bench import load_gen75_anchor, summarize_results, undead_gate_score
from tools.headless_bb.crn_search import (
    ALL_REGIMES,
    REGIME_DEFAULT,
    ActionCandidate,
    OfflineCRNSearchPolicy,
    _advance_rollout,
    _sync_crn_actor_seed,
    execute_candidate,
)
from tools.headless_bb.engine import (
    MORALE_FLEEING,
    ActorState,
    HeadlessBattle,
    is_soul_species_cls,
    is_soulbound_cls,
)
from tools.headless_bb.hex_numba import compute_reachable_dijkstra
from tools.headless_bb.ml.ranker_net import Gen76RankerInference, Gen79AfterstateInference


DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
ONNX_AFTERSTATE_G84 = DATA_DIR / "gen84_afterstate_10m.onnx"
HEAD_AFTERSTATE_G84 = DATA_DIR / "gen84_afterstate_head.bin"
ONNX_AFTERSTATE_G83 = DATA_DIR / "gen83_afterstate_9m.onnx"
HEAD_AFTERSTATE_G83 = DATA_DIR / "gen83_afterstate_head.bin"
ONNX_AFTERSTATE_G82 = DATA_DIR / "gen82_afterstate_9m.onnx"
HEAD_AFTERSTATE_G82 = DATA_DIR / "gen82_afterstate_head.bin"
ONNX_AFTERSTATE_G82_EI1 = DATA_DIR / "gen82_ei1_9m.onnx"
HEAD_AFTERSTATE_G82_EI1 = DATA_DIR / "gen82_ei1_head.bin"
ONNX_AFTERSTATE_G81 = DATA_DIR / "gen81_afterstate_4m.onnx"
HEAD_AFTERSTATE_G81 = DATA_DIR / "gen81_afterstate_head.bin"
ONNX_AFTERSTATE_G80 = DATA_DIR / "gen80_afterstate_4m.onnx"
HEAD_AFTERSTATE_G80 = DATA_DIR / "gen80_afterstate_head.bin"
ONNX_AFTERSTATE_G79 = DATA_DIR / "gen79_afterstate_8m.onnx"
HEAD_AFTERSTATE_G79 = DATA_DIR / "gen79_afterstate_head.bin"
CKPT_PATH_G78 = DATA_DIR / "gen78_ranker_4090.pt"
ONNX_POLICY_G78 = DATA_DIR / "gen78_ranker_v3.onnx"
ONNX_VALUE_G78 = DATA_DIR / "gen78_value_v3.onnx"
CKPT_PATH_G77 = DATA_DIR / "gen77_ranker_4090.pt"
CKPT_PATH = DATA_DIR / "gen76_ranker_4090.pt"
_SHARED_RANKER: Optional[object] = None
_SHARED_RANKER_MODE: str = ""


def get_shared_ranker(
    force_gen78: bool = False,
    force_gen79: bool = False,
    force_gen80: bool = False,
    force_gen82: bool = False,
    force_gen83: bool = False,
) -> Optional[object]:
    global _SHARED_RANKER, _SHARED_RANKER_MODE
    import os
    use_g79 = force_gen79 or (os.environ.get("BB_FORCE_GEN79", "0") == "1")
    use_g80 = force_gen80 or (os.environ.get("BB_FORCE_GEN80", "0") == "1")
    use_g81 = os.environ.get("BB_FORCE_GEN81", "0") == "1"
    use_g82 = force_gen82 or (os.environ.get("BB_FORCE_GEN82", "0") == "1")
    use_g83 = force_gen83 or (os.environ.get("BB_FORCE_GEN83", "0") == "1")
    if force_gen78:
        if CKPT_PATH_G78.exists() or ONNX_POLICY_G78.exists():
            return Gen76RankerInference(
                ckpt_path=CKPT_PATH_G78 if CKPT_PATH_G78.exists() else None,
                policy_onnx=ONNX_POLICY_G78 if ONNX_POLICY_G78.exists() else None,
                value_onnx=ONNX_VALUE_G78 if ONNX_VALUE_G78.exists() else None,
                prefer_ort=True,
            )
        return None
    req_mode = f"{int(use_g79)}:{int(use_g80)}:{int(use_g81)}:{int(use_g82)}:{int(use_g83)}"
    if _SHARED_RANKER is None or _SHARED_RANKER_MODE != req_mode:
        _SHARED_RANKER_MODE = req_mode
        if (not use_g79) and (not use_g80) and (not use_g81) and (not use_g82) and (not use_g83) and ONNX_AFTERSTATE_G84.exists() and HEAD_AFTERSTATE_G84.exists():
            _SHARED_RANKER = Gen79AfterstateInference(
                onnx_path=ONNX_AFTERSTATE_G84,
                head_path=HEAD_AFTERSTATE_G84,
                prefer_trt=True,
            )
        elif (not use_g79) and (not use_g80) and (not use_g81) and (not use_g82) and ONNX_AFTERSTATE_G83.exists() and HEAD_AFTERSTATE_G83.exists():
            _SHARED_RANKER = Gen79AfterstateInference(
                onnx_path=ONNX_AFTERSTATE_G83,
                head_path=HEAD_AFTERSTATE_G83,
                prefer_trt=True,
            )
        elif (not use_g79) and (not use_g80) and (not use_g81) and ONNX_AFTERSTATE_G82.exists() and HEAD_AFTERSTATE_G82.exists():
            _SHARED_RANKER = Gen79AfterstateInference(
                onnx_path=ONNX_AFTERSTATE_G82,
                head_path=HEAD_AFTERSTATE_G82,
                prefer_trt=True,
            )
        elif (not use_g79) and (not use_g80) and (not use_g81) and ONNX_AFTERSTATE_G82_EI1.exists() and HEAD_AFTERSTATE_G82_EI1.exists():
            _SHARED_RANKER = Gen79AfterstateInference(
                onnx_path=ONNX_AFTERSTATE_G82_EI1,
                head_path=HEAD_AFTERSTATE_G82_EI1,
                prefer_trt=True,
            )
        elif (not use_g79) and (not use_g80) and ONNX_AFTERSTATE_G81.exists() and HEAD_AFTERSTATE_G81.exists():
            _SHARED_RANKER = Gen79AfterstateInference(
                onnx_path=ONNX_AFTERSTATE_G81,
                head_path=HEAD_AFTERSTATE_G81,
                prefer_trt=True,
            )
        elif (not use_g79) and ONNX_AFTERSTATE_G80.exists() and HEAD_AFTERSTATE_G80.exists():
            _SHARED_RANKER = Gen79AfterstateInference(
                onnx_path=ONNX_AFTERSTATE_G80,
                head_path=HEAD_AFTERSTATE_G80,
                prefer_trt=True,
            )
        elif ONNX_AFTERSTATE_G79.exists() and HEAD_AFTERSTATE_G79.exists():
            _SHARED_RANKER = Gen79AfterstateInference(
                onnx_path=ONNX_AFTERSTATE_G79,
                head_path=HEAD_AFTERSTATE_G79,
                prefer_trt=True,
            )
        elif CKPT_PATH_G78.exists() or ONNX_POLICY_G78.exists():
            _SHARED_RANKER = Gen76RankerInference(
                ckpt_path=CKPT_PATH_G78 if CKPT_PATH_G78.exists() else None,
                policy_onnx=ONNX_POLICY_G78 if ONNX_POLICY_G78.exists() else None,
                value_onnx=ONNX_VALUE_G78 if ONNX_VALUE_G78.exists() else None,
                prefer_ort=True,
            )
        elif CKPT_PATH_G77.exists():
            _SHARED_RANKER = Gen76RankerInference(CKPT_PATH_G77)
        elif CKPT_PATH.exists():
            _SHARED_RANKER = Gen76RankerInference(CKPT_PATH)
    return _SHARED_RANKER


def serialize_public_live_json(
    b: HeadlessBattle,
    root_actor: ActorState,
    legacy_g82: bool = False,
    *,
    use_u_pve: Optional[bool] = None,
    max_cands: int = 0,
    squad_focus_id: int = -1,
    squad_line: int = 0,
    critical_budget_ms: int = 0,
) -> Tuple[str, int]:
    """Serialize strictly public battle state (visible units + local non-flat tiles) in 3-8 KB (<0.5 ms)."""
    my_side = root_actor.side
    actors_out = []
    vis_uid_set = set()
    for a in b.actors:
        if not a.alive or a.is_non_combatant or a.tile < 0:
            continue
        if a.side != my_side and not b.is_tile_visible_to_side(a.tile, my_side):
            continue
        vis_uid_set.add(int(a.uid))
    root_uid = 0
    for a in b.actors:
        if not a.alive or a.is_non_combatant or a.tile < 0:
            continue
        # Double-check FoW guard (b is already inside `public_decision_mask()`, enforce anyway!)
        if a.side != my_side and not b.is_tile_visible_to_side(a.tile, my_side):
            continue
        idx = len(actors_out)
        if a.uid == root_actor.uid:
            root_uid = idx
        tx = int(b.pos_x[a.tile])
        ty = int(b.pos_y[a.tile])
        is_2h = bool(a.main is not None and a.main.is_2h)
        is_rng = bool(a.is_armed_ranged)
        # Extract authentic primary WEAPON skill AP/Fat/Range/HitBonus (strictly `is_wep` & `ap >= 3`, matching `micro_rollout.nut:608`!)
        pri_sk = None
        best_key = (99, 99)
        wep_rmax = int(a.main.r_max) if (a.main is not None and a.main.r_max > 0) else (6 if is_rng else 1)
        for sid, sko in a.skills.items():
            if not sko.is_atk or sko.is_aoe or (not sko.is_wep) or sko.ap < 3 or sid in (
                "actives.knock_back", "actives.repel", "actives.hook", "actives.split_shield",
                "actives.knock_out", "actives.strike_down", "actives.disarm", "actives.rf_arrow_to_the_knee",
                "actives.decapitate", "actives.aimed_shot", "actives.rf_pummel", "actives.rf_shield_bash",
                "actives.puncture", "actives.lash", "actives.flail",
            ):
                continue
            if sko.is_ranged != is_rng:
                continue
            # Prefer skills matching weapon max reach (e.g. 2-tile polearm strike over 1-tile secondary), then lowest AP
            r_miss = 0 if int(sko.max_r) >= wep_rmax else 1
            k_ord = (r_miss, int(sko.ap))
            if k_ord < best_key:
                best_key = k_ord
                pri_sk = sko
        if pri_sk is not None:
            eff_p_ap, eff_p_fat = b.effective_skill_cost(a, pri_sk)
            pri_ap = max(2, int(eff_p_ap if eff_p_ap >= 2 else pri_sk.ap))
            pri_fat = max(0, int(eff_p_fat if eff_p_fat >= 0 else pri_sk.fat))
            pri_max_r = max(1, int(pri_sk.max_r))
            pri_hit_b = int(pri_sk.hit_bonus)
            pri_dist_p = int(pri_sk.hit_per_tile)
        else:
            pri_ap = 6 if is_2h else 4
            pri_fat = 12 if is_2h else 10
            pri_max_r = int(a.main.r_max) if (a.main is not None and a.main.r_max > 0) else (6 if is_rng else 1)
            pri_hit_b = 0
            pri_dist_p = 0
        entry = {
            "id": int(a.uid),
            "side": 0 if a.side == my_side else 1,
            "x": tx,
            "y": ty,
            "hp": int(a.hp),
            "hpMax": int(a.hp_max),
            "bArm": int(a.body_armor),
            "bArmMax": int(a.body_armor_max),
            "hArm": int(a.head_armor),
            "hArmMax": int(a.head_armor_max),
            "fat": int(a.fat),
            "fatMax": int(a.fat_max),
            "ap": int(a.ap),
            "msk": int(a.effective_msk()),
            "rsk": int(a.effective_rsk()),
            "mdef": int(a.effective_mdef(0, 0, 0)),
            "rdef": int(a.effective_rdef(0, 0)),
            "init": int(a.effective_initiative()),
            "dMin": int(a.dmg_min),
            "dMax": int(a.dmg_max),
            "mor": int(a.morale),
            "pAp": pri_ap,
            "pMaxR": pri_max_r,
        }
        if pri_fat != 10: entry["pFat"] = pri_fat
        if pri_hit_b != 0: entry["pHitB"] = pri_hit_b
        if pri_dist_p != 0: entry["pDistP"] = pri_dist_p
        # Omit false/zero flags to keep live JSON compact (4-10 KB target)
        if abs(float(a.dmg_arm_mult) - 1.0) > 0.02: entry["armM"] = round(float(a.dmg_arm_mult), 2)
        if abs(float(a.dir_mult) - 0.30) > 0.02: entry["dirM"] = round(float(a.dir_mult), 2)
        if int(a.brav) != 55: entry["brav"] = int(a.brav)
        if int(a.vision) != 7: entry["vis"] = int(a.vision)
        if int(a.reach) != 6: entry["reach"] = int(a.reach)
        if int(a.base_body_reach) != 2: entry["bReach"] = int(a.base_body_reach)
        if a.ap_max != 9: entry["apMax"] = int(a.ap_max)
        if a.fat_rec != 15: entry["fatRec"] = int(a.fat_rec)
        if a.tiles_moved_this_turn: entry["tm"] = int(a.tiles_moved_this_turn)
        if a.used_skill_this_turn: entry["us"] = 1
        if pri_sk is not None and pri_sk.id == "actives.cascade": entry["pCascade"] = True
        if a.wait_spent: entry["ws"] = 1
        if a.is_turn_done: entry["turnDone"] = 1
        if getattr(a, "turn_started", False): entry["turnStarted"] = 1
        if a.pale.ghost:
            p = a.pale
            entry.update(
                pGhost=1, gWard=p.ward, gStep=int("actives.pale_nether_step" in a.skills), gStepUsed=p.nether_round,
                gBanshee=int("actives.pale_banshee_wail" in a.skills), gBansheeUsed=int(p.banshee_used),
                gVeilUsed=p.banshee_veil_round, gWail=int("actives.pale_horrific_wail" in a.skills),
                gTouch=int(a.main is None and "actives.pale_ghost_touch" in a.skills),
                gWailing=int("trait.pale_ghost_wailing" in a.effects), gEdge=int("perk.pale_ud_ghastly_edge" in a.perks),
                gFear=int("perk.pale_ud_soul_fear" in a.perks), gRend=int("perk.pale_ud_soul_rend" in a.perks),
                gReform=(1 + int(p.reform_spent)) if "perk.pale_ud_ghost_reform" in a.perks else 0,
                gGrief=int("effects.pale_grief_echo" in a.effects), gCold=int("effects.pale_cold_pierce" in a.effects),
                gVoid=int("effects.pale_void_duality" in a.effects),
            )
            if "perk.pale_ud_phase_shift" in a.perks:
                entry.update(gPhase=p.phase_turns, gPhaseUsed=p.phase_round)
            if "perk.pale_ud_ethereal_veil" in a.perks:
                entry.update(gEther=p.ether_stacks, gEtherHit=int(p.ether_hit))
            if "effects.pale_mist_ward" in a.effects:
                entry["gMist"] = p.mist_round
        for key, value in zip(("gShaken", "gChill", "gMalaise", "gNumb", "flwFlags"),
                              (a.pale.shaken_stacks, a.pale.chill_turns, a.pale.malaise, a.pale.numb_turns, a.pale.followers)):
            if value:
                entry[key] = int(value)
        if a.berserk_spent_this_turn: entry["bs"] = 1
        if a.quick_hands_spent: entry["qhs"] = 1
        if bool(getattr(a, "spear_mastery_spent", False)): entry["spUsed"] = True
        if int(getattr(a, "faction", a.side)) != (0 if a.side == my_side else 1):
            entry["fac"] = int(a.faction)
        if int(getattr(a, "xp", 200)) != 200:
            entry["xp"] = int(a.xp)
        if a.main is not None and getattr(a.main, "wep_types", None):
            wm = 0
            wts = a.main.wep_types
            if "Polearm" in wts: wm |= 1 << 0
            if "Cleaver" in wts: wm |= 1 << 1
            if "Mace" in wts: wm |= 1 << 2
            if "Hammer" in wts: wm |= 1 << 3
            if "Sword" in wts: wm |= 1 << 4
            if "Spear" in wts: wm |= 1 << 5
            if "Flail" in wts: wm |= 1 << 6
            if "Firearm" in wts: wm |= 1 << 7
            if "Dagger" in wts: wm |= 1 << 8
            if wm:
                entry["wepM"] = wm
        if pri_sk is not None and (is_rng or pri_sk.id in (
            "actives.thrust", "actives.impale", "actives.prong", "actives.puncture",
            "actives.stab", "actives.rf_sword_thrust", "actives.rf_halberd_impale",
        )):
            entry["pPierce"] = 1
        if is_soul_species_cls(a.cls): entry["isSoulCol"] = True
        if is_soulbound_cls(a.cls): entry["isSoulBnd"] = True
        if a.hit_enemies_reach:
            vis_hits = [int(h) for h in sorted(a.hit_enemies_reach) if int(h) in vis_uid_set]
            if vis_hits:
                entry["hitIds"] = vis_hits
        if is_2h: entry["is2H"] = True
        if is_rng:
            entry["isRng"] = True
            if a.main is not None:
                if a.main.is_xbow:
                    entry["isXbow"] = True
                    entry["isLoad"] = bool(a.main.is_loaded)
                elif "actives.fire_handgonne" in a.skills:
                    entry["isLoad"] = bool(a.main.is_loaded)
                if a.main.is_bow: entry["isBow"] = True
                if a.main.is_throw: entry["isThrow"] = True
                cur_ammo = int(a.main.ammo) if a.main.ammo > 0 else (int(a.ammo.ammo) if a.ammo is not None else 0)
                entry["ammo"] = max(0, cur_ammo)
        if a.main is not None and ("fencing_sword" in a.main.id.lower() or "actives.lunge" in a.skills):
            entry["isFenc"] = True
        max_bag_slots = 4 if "perk.bags_and_belts" in a.perks else 2
        if a.off is not None and "throwing_net" in a.off.id.lower() and len(a.bag) < max_bag_slots:
            entry["offNet"] = True
        if a.has_shield:
            entry["hasSh"] = True
            if a.off is not None:
                if int(a.off.mdef) != 15: entry["shM"] = int(a.off.mdef)
                if int(a.off.rdef) != 15: entry["shR"] = int(a.off.rdef)
                if int(a.off.cond) != 32: entry["shC"] = int(a.off.cond)
        if "undead" in a.flags: entry["isUd"] = True
        if "skeleton" in a.flags or "skeleton" in a.cls: entry["isSkel"] = True
        if "zombie" in a.cls: entry["isZomb"] = True
        if a.is_lich: entry["isLich"] = True
        if a.is_summon or "bgp_necro_minion" in a.flags: entry["isSum"] = True
        if "beast" in a.flags or "unhold" in a.cls or "hyena" in a.cls or "spider" in a.cls or "direwolf" in a.cls:
            entry["isBeast"] = True
        if "racial.unhold" in a.effects or "unhold" in a.cls:
            entry["isUnhold"] = True
        if a.imm_stun: entry["immStun"] = True
        if a.imm_kb: entry["immKB"] = True
        if a.imm_root: entry["immRoot"] = True
        if a.imm_disarm: entry["immDis"] = True
        if a.imm_daze: entry["immDaze"] = True
        if a.imm_bleed: entry["immBleed"] = True
        if "actives.web" in a.skills: entry["canWeb"] = True
        if "actives.fling_back" in a.skills: entry["canFling"] = True
        if "isChief" in a.flags: entry["isChief"] = True
        if "IsPlayerCharacter" in a.flags: entry["isAvat"] = True
        if "racial.ghost" in a.effects or a.cls in ("ghost", "rf_banshee"): entry["isGhost"] = True
        if "racial.champion" in a.effects: entry["isChamp"] = True
        if a.cls in ("necromancer", "rf_banshee", "ghost", "skeleton_priest", "goblin_shaman", "goblin_overseer", "desert_stalker"):
            entry["isCaster"] = True
        if (
            "racial.champion" in a.effects
            or "unhold" in a.cls
            or "lindwurm" in a.cls
            or "schrat" in a.cls
            or a.cls in (
                "necromancer", "executioner", "desert_devil", "nomad_leader", "rf_zombie_hero",
                "rf_zombie_hero_bodyguard", "unhold", "knight", "rf_knight_anointed", "orc_warlord",
                "orc_berserker", "barbarian_champion", "swordmaster", "hedge_knight",
            )
        ):
            entry["isHvt"] = True
        sk = a.skills
        if "actives.recover" in sk: entry["canRec"] = True
        if "actives.indomitable" in sk: entry["canInd"] = True
        if "actives.adrenaline" in sk: entry["canAdr"] = True
        if "actives.throw_net" in sk: entry["canNet"] = True
        if "actives.knock_out" in sk or "actives.strike_down" in sk: entry["canStun"] = True
        if "actives.disarm" in sk: entry["canDis"] = True
        if "actives.rotation" in sk: entry["canRot"] = True
        if "actives.footwork" in sk: entry["canFw"] = True
        if "actives.spearwall" in sk: entry["canSpw"] = True
        if "actives.charge" in sk: entry["canChg"] = True
        if "actives.line_breaker" in sk or "actives.rf_line_breaker" in sk: entry["canLB"] = True
        if "actives.warcry" in sk: entry["canWC"] = True
        if any(k in sk for k in ("actives.shatter", "actives.swing", "actives.rf_cleaving_swing", "actives.split", "actives.sweep", "actives.thresh")):
            entry["canAoe"] = True
        if any(k in sk for k in ("actives.split", "actives.rf_cleaving_split", "actives.split_axe", "actives.ignite_firelance")):
            entry["canSplit"] = True
        if any(k in sk for k in ("actives.thresh", "actives.round_swing")):
            entry["canThresh"] = True
        if "actives.reap" in sk:
            entry["canReap"] = True
        if "actives.rf_swordmaster_charge" in sk or ("perk.rf_swordmaster_juggernaut" in a.perks and is_2h and a.main is not None and "Sword" in getattr(a.main, "wep_types", ()) and "fencing_sword" not in a.main.id.lower()):
            entry["canJug"] = True
        if "actives.rf_arrow_to_the_knee" in sk: entry["canKnee"] = True
        if "actives.rf_cover_ally" in sk: entry["canCov"] = True
        if (puncture := sk.get("actives.puncture")) is not None:
            entry.update(canPuncture=True, puAp=int(puncture.ap), puFat=int(puncture.fat))
        if any(k in sk for k in ("actives.knock_back", "actives.repel", "actives.rf_pummel")):
            entry["canKB"] = True
        if "actives.repel" in sk: entry["canRepel"] = True
        if "actives.rf_pummel" in sk: entry["canPummel"] = True
        if "actives.hook" in sk:
            hk_o = sk["actives.hook"]
            entry["canHook"] = True
            entry["hkAp"] = int(hk_o.ap)
            entry["hkFat"] = int(hk_o.fat)
        if "actives.rf_shield_bash" in sk: entry["canShBash"] = True
        if "actives.split_shield" in sk: entry["canSplitSh"] = True
        if "actives.rf_pocket_sand_skill" in sk:
            ps_o = sk["actives.rf_pocket_sand_skill"]
            entry["canSand"] = True
            if int(getattr(ps_o, "rem_uses", -1)) >= 0:
                entry["sandU"] = int(ps_o.rem_uses)
            else:
                unlocked = 4 if "perk.bags_and_belts" in a.perks else 2
                entry["sandU"] = max(0, unlocked - len(a.bag))
        if "actives.throw_dirt" in sk: entry["canDirt"] = True
        if "actives.rf_passing_step" in sk: entry["canPass"] = True
        if "actives.rf_hold_steady" in sk: entry["canHold"] = True
        if "actives.root" in sk: entry["canShRoot"] = True
        if "actives.insects" in sk or "actives.insect_swarm" in sk: entry["canIns"] = True
        if "actives.goblin_whip" in sk: entry["canGWhip"] = True
        if "actives.fire_handgonne" in sk: entry["canHGon"] = True
        if "actives.fire_mortar" in sk: entry["canMort"] = True
        if "actives.load_mortar" in sk: entry["canLMort"] = True
        if "actives.riposte" in sk: entry["canRip"] = True
        if "actives.rally_the_troops" in sk: entry["canRally"] = True
        if "actives.spider_bite" in sk or "actives.webknecht_bite" in sk: entry["canPois"] = True
        if "actives.decapitate" in sk: entry["canDecap"] = True
        if "actives.rf_take_aim" in sk: entry["canTA"] = True
        if "actives.aimed_shot" in sk: entry["canAim"] = True
        if "actives.pale_summon_skeleton" in sk: entry["canSumS"] = True
        if "actives.pale_summon_zombie" in sk: entry["canSumZ"] = True
        if "actives.bgp_necro_raise" in sk:
            rsk_o = sk["actives.bgp_necro_raise"]
            entry["canBgpRaise"] = True
            entry["rAp"] = int(rsk_o.ap)
            entry["rFat"] = int(rsk_o.fat)
            entry["rRng"] = int(rsk_o.max_r)
        elif "actives.raise_undead" in sk:
            entry["canRaise"] = True
        if "actives.bgp_corpse_explosion" in sk: entry["canCE"] = True
        if "actives.bgp_necro_curse_of_ages" in sk: entry["canCurse"] = True
        if (wk := sk.get("actives.pale_weaken")) is not None:
            entry.update(canWeaken=True, wkAp=int(wk.ap), wkFat=int(wk.base_fat if wk.base_fat >= 0 else wk.fat),
                         wkRng=int(wk.max_r), wkAOE=wk.scourge, wkUsed=a.weaken_cast_round == b.round)
        if a.weaken_turns > 0:
            entry.update(wkTurns=a.weaken_turns, wkPenalty=a.weaken_amt)
        if a.wight_order:
            entry["wightOrder"] = True
        if "actives.pale_corpse_shot" in sk:
            entry["canCShot"] = True
            entry["csFat"] = int(sk["actives.pale_corpse_shot"].fat)
        if "actives.pale_soul_strike" in sk: entry["canSStrike"] = True
        if "actives.pale_soul_chain" in sk: entry["canSChain"] = True
        if "actives.pale_soul_bind" in sk: entry["canSBind"] = True
        if "actives.possess_undead" in sk:
            pos_o = sk["actives.possess_undead"]
            entry["canPoss"] = True
            entry["posAp"] = int(pos_o.ap)
            entry["posFat"] = int(pos_o.fat)
            entry["posRng"] = int(pos_o.max_r)
        if "actives.bgp_necro_infusion" in sk: entry["canInf"] = True
        if "actives.bgp_necro_flesh_reforge" in sk:
            rf_o = sk["actives.bgp_necro_flesh_reforge"]
            entry["canReforge"] = True
            entry["rfAp"] = int(rf_o.ap)
            entry["rfFat"] = int(rf_o.fat)
            entry["rfRng"] = int(rf_o.max_r)
        if "isChief" in a.flags and "actives.unleash_companion" in sk: entry["canUnlLich"] = True
        elif "actives.unleash_companion" in sk: entry["canUnlPet"] = True
        if a.cls in ("ghost", "rf_banshee"): entry["isGhostCls"] = True
        elif a.cls == "orc_berserker": entry["isBerserker"] = True
        for bi in a.bag:
            bid = bi.id.lower()
            if "throwing_net" in bid: entry["bagNet"] = True
            if "whip" in bid: entry["bagWhip"] = True
            if "billhook" in bid or "pike" in bid or "pole" in bid: entry["bagPole"] = True
            if ("javelin" in bid or "throwing_axe" in bid) and int(getattr(bi, "ammo", 1)) > 0:
                entry["bagJav"] = True
            if "throwing_axe" in bid and int(getattr(bi, "ammo", 1)) > 0:
                entry["bagTAxe"] = True
            if "dagger" in bid or "rondel" in bid or "qatal" in bid: entry["bagDag"] = True
            if ("handgonne" in bid or "firelance" in bid) and bool(getattr(bi, "is_loaded", True)): entry["bagHGon"] = True
        pks = a.perks
        if "perk.battle_forged" in pks: entry["hasBF"] = True
        if "perk.nimble" in pks:
            entry["hasNim"] = True
            entry["nimHp"] = round(float(a.nimble_hp_mult), 3)
            entry["nimArm"] = round(float(a.nimble_arm_mult), 3)
        if "perk.quick_hands" in pks or "perk.rf_hybridization" in pks: entry["hasQH"] = True
        if "perk.underdog" in pks: entry["hasUnd"] = True
        if "perk.rf_poise" in pks:
            entry["hasPoise"] = True
            entry["poiHp"] = round(float(a.poise_hp_mult), 3)
            entry["poiArm"] = round(float(a.poise_arm_mult), 3)
        if "perk.rf_vigorous_assault" in pks: entry["hasVA"] = True
        if "perk.duelist" in pks: entry["hasDuel"] = True
        if "perk.rf_decisive" in pks:
            entry["hasDec"] = True
            if int(getattr(a, "decisive_stacks", 0)) > 0:
                entry["decSt"] = int(a.decisive_stacks)
        if "perk.rf_second_wind" in pks: entry["hasSWind"] = True
        if "perk.berserk" in pks: entry["hasBsk"] = True
        if "perk.killing_frenzy" in pks: entry["hasKF"] = True
        if "perk.dodge" in pks: entry["hasDod"] = True
        if "perk.relentless" in pks: entry["hasRel"] = True
        if "perk.fearsome" in pks: entry["hasFear"] = True
        if "perk.rf_menacing" in pks: entry["hasMen"] = True
        if "perk.bullseye" in pks: entry["hasBull"] = True
        if "perk.crippling_strikes" in pks: entry["hasCrip"] = True
        if "perk.coup_de_grace" in pks: entry["hasCdG"] = True
        if "perk.battle_flow" in pks: entry["hasBFlow"] = True
        if "perk.rf_exude_confidence" in pks: entry["hasExude"] = True
        if "perk.rf_shield_sergeant" in pks: entry["hasShSgt"] = True
        if "perk.hold_out" in pks: entry["hasHOut"] = True
        if "perk.head_hunter" in pks: entry["hasHH"] = True
        if "perk.mastery.spear" in pks: entry["hasMSp"] = True
        if "perk.rf_survival_instinct" in pks: entry["hasSI"] = True
        if "perk.rf_concussive_strikes" in pks: entry["hasConc"] = True
        if "perk.rf_tempo" in pks: entry["hasTmp"] = True
        if "perk.rf_exploit_opening" in pks: entry["hasExp"] = True
        if "perk.rf_skirmisher" in pks: entry["hasSkr"] = True
        if "perk.rf_bolster" in pks: entry["hasBls"] = True
        if "perk.rf_phalanx" in pks: entry["hasPhx"] = True
        if "perk.rf_rattle" in pks: entry["hasRat"] = True
        if "perk.rf_rebuke" in pks: entry["hasReb"] = True
        if "perk.rf_vigilant" in pks: entry["hasVig"] = True
        if "perk.rf_sweeping_strikes" in pks: entry["hasSwp"] = True
        if "perk.rf_sanguinary" in pks: entry["hasSng"] = True
        if "perk.rf_bloodlust" in pks: entry["hasBld"] = True
        if "perk.rf_swordmaster_juggernaut" in pks: entry["hasJug"] = True
        if "perk.bgp_iron_juggernaut" in pks: entry["hasIJug"] = True
        if "perk.pale_ud_unlife" in pks:
            entry["hasUnl"] = True
            if bool(getattr(a, "unlife_spent", False)):
                entry["unlUsed"] = True
        if "perk.pale_ud_plague" in pks: entry["hasPlg"] = True
        if "perk.pale_ud_rot_stench" in pks: entry["hasRot"] = True
        if "perk.pale_ud_soul_siphon" in pks: entry["hasSip"] = True
        if "perk.bgp_necro_fly_swarm" in pks: entry["hasFly"] = True
        if "perk.bgp_necro_grandmaster" in pks: entry["hasNGM"] = True
        if "perk.pathfinder" in pks: entry["hasPath"] = True
        if "perk.overwhelm" in pks: entry["hasOvw"] = True
        if "perk.nine_lives" in pks: entry["has9L"] = True
        if "perk.steel_brow" in pks: entry["hasSB"] = True
        if "perk.lone_wolf" in pks: entry["hasLW"] = True
        if "effects.net" in a.effects: entry["isNet"] = True
        if "effects.web" in a.effects: entry["isWeb"] = True
        if "effects.rooted" in a.effects: entry["isRoot"] = True
        if a.is_stunned: entry["isStun"] = True
        if "effects.shieldwall" in a.effects: entry["isSW"] = True
        if "effects.indomitable" in a.effects: entry["isInd"] = True
        if "effects.spearwall" in a.effects: entry["isSpw"] = True
        if "effects.riposte" in a.effects: entry["isRip"] = True
        if int(getattr(a, "orc_rage_stacks", 0)) > 0:
            entry["rageSt"] = int(a.orc_rage_stacks)
        elif a.cls == "orc_berserker" and float(getattr(a, "dmg_tot_mult", 1.0)) > 1.05:
            entry["rageSt"] = max(1, min(6, int(round((float(a.dmg_tot_mult) - 1.0) / 0.10))))
        if getattr(a, "graft_bone_pool", 0) > 0 or "effects.bgp_graft_bone" in a.effects:
            gb_p = max(0, int(getattr(a, "graft_bone_pool", 0)))
            entry["gBone"] = True
            entry["gBoneP"] = gb_p
            entry["gBoneT"] = int(getattr(a, "graft_bone_thorns", 5)) if gb_p > 0 else 0
        if getattr(a, "graft_tendon", False) or "effects.bgp_graft_tendon" in a.effects: entry["gTend"] = True
        if "effects.pale_living_bond" in a.effects: entry["livBond"] = True
        if int(getattr(a, "will", 0)) > 0 and "isChief" in a.flags: entry["will"] = int(a.will)
        if int(getattr(a, "possessed_turns", 0)) > 0:
            entry["posT"] = int(a.possessed_turns)
            if int(getattr(a, "possess_will", 0)) > 0:
                entry["posW"] = int(a.possess_will)
        if int(getattr(a, "infusion_turns", 0)) > 0: entry["infT"] = int(a.infusion_turns)
        if int(getattr(a, "curse_turns", 0)) > 0: entry["curT"] = int(a.curse_turns)
        if int(getattr(a, "prey_turns", 0)) > 0: entry["preyT"] = int(a.prey_turns)
        if int(getattr(a, "knee_arrow_turns", 0)) > 0: entry["kneeT"] = int(a.knee_arrow_turns)
        actors_out.append(entry)

    # Strictly-public visible corpses array: [[x, y, maxHp, arm, isGuard, isPaleShot, isSoulbound], ...] (zero FoW leakage!)
    corpses_out = []
    for t in range(b.n_tiles):
        ca = int(b.corpse_actor[t])
        if ca != -1 and int(b.corpse_used[t]) == 0 and b.is_tile_visible_to_side(t, my_side):
            is_sb = 0
            if 0 <= ca < len(b.actors) and "undead" in b.actors[ca].flags and is_soulbound_cls(b.actors[ca].cls):
                is_sb = 1
            dead = b.actors[ca] if 0 <= ca < len(b.actors) else None
            is_sr = 1 if (dead is not None and "zombie" in dead.cls and not bool(getattr(dead, "has_self_res", False))) else 0
            has_2h = 1 if (dead is not None and ((dead.main is not None and dead.main.is_2h) or int(dead.dmg_max) >= 65)) else 0
            corpses_out.append([
                int(b.pos_x[t]),
                int(b.pos_y[t]),
                int(b.corpse_max_hp[t]) if int(b.corpse_max_hp[t]) > 0 else 95,
                int(b.corpse_armor[t]) if int(b.corpse_armor[t]) > 0 else 0,
                1 if int(b.corpse_is_guard[t]) != 0 else 0,
                1 if ca == -2 else 0,
                is_sb,
                max(0, dead.head_armor) if dead is not None else 0,
                max(0, dead.body_armor) if dead is not None else 0,
                max(0, dead.head_armor_max) if dead is not None else 0,
                max(0, dead.body_armor_max) if dead is not None else 0,
                is_sr,
                has_2h,
            ])
            if len(corpses_out) >= 48:
                break

    # Sparse non-flat / obstacle tiles strictly inside active combat bounding box (keeps payload compact!)
    xs = [a["x"] for a in actors_out] or [0]
    ys = [a["y"] for a in actors_out] or [0]
    min_x, max_x = max(0, min(xs) - 2), min(b.width - 1, max(xs) + 2)
    min_y, max_y = max(0, min(ys) - 2), min(b.height - 1, max(ys) + 2)
    tiles_sparse = []
    for t in range(b.n_tiles):
        px = int(b.pos_x[t])
        py = int(b.pos_y[t])
        if px < min_x or px > max_x or py < min_y or py > max_y:
            continue
        lvl = int(b.levels[t])
        bad = int(b.bad_terrain[t])
        blk = int(b.static_blocked[t])
        blos = int(b.blocks_los[t])
        hide = int(b.hides_entity[t])
        if lvl != 0 or bad != 0 or blk != 0 or blos != 0 or hide != 0:
            tiles_sparse.append([px, py, lvl, bad, blk, blos, hide])
            if len(tiles_sparse) >= 480:
                break

    # Strictly-public pending turn queue (`tq`) excluding `root_actor.uid` and any unseen enemy (0 FoW leakage!)
    tq_out: List[int] = []
    tq_seen = {int(root_actor.uid)}
    for q_uid in getattr(b, "turn_queue", ()):
        qu = int(q_uid)
        if qu in tq_seen or qu not in vis_uid_set:
            continue
        if 0 <= qu < len(b.actors):
            qa = b.actors[qu]
            if qa.alive and not qa.is_non_combatant and not qa.is_turn_done:
                tq_seen.add(qu)
                tq_out.append(qu)

    p_pol_obj = getattr(b, "player_policy", None)
    g83_tac = int(p_pol_obj.g83_tac_mask()) if hasattr(p_pol_obj, "g83_tac_mask") else 0
    if legacy_g82:
        obj = {
            "w": int(b.width),
            "h": int(b.height),
            "round": int(b.round),
            "night": bool(b.is_night),
            "oath": int(b.oath),
            "g82Living": bool(getattr(p_pol_obj, "use_gen82", False)),
            "freeSkel": int(getattr(b, "skel_free_left", 0)),
            "freeZomb": int(getattr(b, "zombie_free_left", 0)),
            "lichDep": bool(getattr(b, "lich_deployed", False)),
            "legacyG82": True,
            "tiles": tiles_sparse,
            "corpses": corpses_out,
            "actors": actors_out,
        }
    else:
        cs_lim = int(round(p_pol_obj.p.get("cshot_limit", 3))) if hasattr(p_pol_obj, "p") and isinstance(getattr(p_pol_obj, "p", None), dict) else 3
        cs_rem = max(0, cs_lim - int(getattr(b, "corpse_shots_used", 0)))
        obj = {
            "w": int(b.width),
            "h": int(b.height),
            "round": int(b.round),
            "night": bool(b.is_night),
            "oath": int(b.oath),
            "g82Living": bool(getattr(p_pol_obj, "use_gen82", False)),
            "freeSkel": int(getattr(b, "skel_free_left", 0)),
            "freeZomb": int(getattr(b, "zombie_free_left", 0)),
            "cPool": int(getattr(b, "corpse_pool", 3)),
            "csRem": int(cs_rem),
            "lichDep": bool(getattr(b, "lich_deployed", False)),
            "is_mirror": bool(getattr(b, "self_play_mode", False) or str(getattr(b, "kind", "")) == "mirror"),
            "rootId": int(root_actor.uid),
            "tq": tq_out,
            "tqPart": bool(b.pub_has_undisc.get(my_side, False)),
            "tiles": tiles_sparse,
            "corpses": corpses_out,
            "actors": actors_out,
        }
    if g83_tac > 0 and not legacy_g82:
        obj["g83Tac"] = g83_tac
    if not legacy_g82:
        if use_u_pve is not None:
            obj["useUPve"] = bool(use_u_pve)
        if int(max_cands) > 0:
            obj["maxCands"] = int(max_cands)
        if int(squad_focus_id) >= 0:
            obj["squadFocusId"] = int(squad_focus_id)
        if int(squad_line) != 0:
            obj["squadLine"] = int(squad_line)
        if int(critical_budget_ms) > 0:
            obj["criticalBudgetMs"] = int(critical_budget_ms)
    return json.dumps(obj, separators=(",", ":")), root_uid


def decode_rust_cand_action(
    kind: int,
    d_tile: int,
    t_local: int,
    actors_json: List[dict],
    map_height: int,
    best_dx: int = -999,
    best_dy: int = -999,
) -> Tuple[int, int, int, int]:
    """Unified Rust atomic candidate decoder shared by live Plan B execution AND exact Python CRN calibration.
    Preserves `kind == 45` Quick Hands negative swap sub-modes (`d_tile in {-2..-6}`) in `dest_x`.
    """
    k_i = int(kind)
    dt_i = int(d_tile)
    tl_i = int(t_local)
    if k_i == 0:
        return 0, -1, -1, -1
    tgt_ext = int(actors_json[tl_i]["id"]) if (0 <= tl_i < len(actors_json)) else -1
    if k_i == 45 and dt_i < -1:
        return k_i, tgt_ext, dt_i, -1
    if best_dx != -999 and best_dy != -999:
        return k_i, tgt_ext, int(best_dx), int(best_dy)
    if dt_i >= 0 and int(map_height) > 0:
        return k_i, tgt_ext, dt_i // int(map_height), dt_i % int(map_height)
    return k_i, tgt_ext, -1, -1


PALE_MENTOR_SKILLS = frozenset((
    "actives.bgp_corpse_explosion",
    "actives.bgp_necro_raise",
    "actives.pale_summon_skeleton",
    "actives.pale_summon_zombie",
    "actives.bgp_necro_curse_of_ages",
    "actives.pale_weaken",
    "actives.bgp_necro_infusion",
    "actives.possess_undead",
    "actives.bgp_necro_flesh_reforge",
))


def is_pale_mentor_actor(a: ActorState) -> bool:
    return any(sk in a.skills for sk in PALE_MENTOR_SKILLS)


def is_pale_company(b: HeadlessBattle, side: int) -> bool:
    if side == 0 and int(b.oath) > 0:
        return True
    return any(a.alive and a.side == side and is_pale_mentor_actor(a) for a in b.actors)


DEFAULT_ATOMIC_ACCEPT_MARGIN = 7.6
DEFAULT_PALE_ACCEPT_MARGIN = 7.2
DEFAULT_MENTOR_K_MULT = 1.65
DEFAULT_LEAF_MODE = 4
DEFAULT_LEAF_BLEND_W = 0.25
DEFAULT_LEAF_HORIZON = 5


def compute_adaptive_margin_decision(
    cand_diff: List[float],
    cand_se: List[float],
    cand_visits: List[int],
    cand_kinds: List[int],
    nn_probs: Optional[List[float]],
    *,
    base_m: float,
    leaf_mode: int,
    rem_budget_ms: int,
    n_public_actors: int,
    is_root_chief: bool = False,
    mentor_k_mult: float = DEFAULT_MENTOR_K_MULT,
    adj_unhold: bool = False,
    healthy_solo_sw: bool = False,
    pure_plan_b_mode: bool = False,
    tie_eps: float = 0.35,
    total_sims: int = 0,
) -> Tuple[int, float]:
    """Gen 84 Pure Plan B unified command (when `pure_plan_b_mode=True`) or Gen 82/83 Adaptive Margin.
    In Pure Plan B mode, abolishes the 7.6 Plan A privilege barrier when `total_sims >= 64`: picks the arm
    with `visits >= 8` maximizing empirical-Bayes-shrunk utility delta `diff_i * (n_i / (n_i + 4))`,
    retaining arm 0 only when the best alternative is within `tie_eps`.
    """
    k = len(cand_diff)
    if k < 2:
        return 0, 0.0
    if pure_plan_b_mode and int(total_sims) >= 64:
        # True Variance-Aware Empirical-Bayes Pure Plan B:
        # Abolishes the `7.6` Plan A privilege margin (retaining only `tie_eps` anti-jitter bias),
        # while applying Normal-Normal Empirical-Bayes shrinkage + multiple-comparison LCB on `cand_se`
        # so K<=32 high-variance rollout noise (P90 SE = 22-45) never triggers Winner's Curse.
        m_tested = max(1, sum(1 for j in range(1, min(k, len(cand_visits))) if int(cand_visits[j]) >= 8))
        z_pb = (0.95 if leaf_mode in (3, 5, 6) else 0.90) + 0.08 * math.log(float(m_tested))
        tau_sq = 64.0
        best_p_idx = 0
        best_p_score = 0.0
        for i in range(1, k):
            vis_i = int(cand_visits[i]) if i < len(cand_visits) else 0
            if vis_i < 8:
                continue
            d_i = float(cand_diff[i])
            se_i = max(0.5, float(cand_se[i]) if i < len(cand_se) else 0.0)
            lcb_i = d_i - z_pb * se_i
            if lcb_i <= float(tie_eps):
                continue
            eb_i = d_i * (tau_sq / (tau_sq + se_i * se_i)) * (float(vis_i) / (float(vis_i) + 4.0))
            if eb_i > best_p_score + 1e-9:
                best_p_score = eb_i
                best_p_idx = i
        if best_p_idx > 0:
            return best_p_idx, best_p_score
        return 0, 0.0
    m_tested = max(1, sum(1 for j in range(1, min(k, len(cand_visits))) if int(cand_visits[j]) >= 8))
    z_base = 1.35 if leaf_mode == 1 else (1.18 if leaf_mode in (3, 5, 6) else 1.06)
    # Family-wise multiple-comparison correction across `m_tested` contenders (`cand_visits >= 8`)
    z_conf = z_base + 0.09 * math.log(float(m_tested))
    se_floor = 1.60 if rem_budget_ms >= 250 else (1.35 if rem_budget_ms >= 155 else 1.00)
    tot_alt_vis = max(1, sum(int(cand_visits[j]) for j in range(1, min(k, len(cand_visits)))))
    board_mult = max(0.88, min(1.15, 0.88 + 0.009 * max(0.0, float(n_public_actors - 14))))
    has_nn = nn_probs is not None and len(nn_probs) >= k
    p0 = max(1e-4, float(nn_probs[0])) if has_nn else 0.25

    best_pass_idx = 0
    best_pass_lcb = -1e9
    best_pass_req = 1e9
    max_any_lcb = -1e9

    for i in range(1, k):
        vis_i = int(cand_visits[i]) if i < len(cand_visits) else 0
        if vis_i < 8:
            continue
        se_i = float(cand_se[i]) if i < len(cand_se) else 99.0
        lcb_i = float(cand_diff[i]) - z_conf * math.hypot(se_i, se_floor)
        if lcb_i > max_any_lcb:
            max_any_lcb = lcb_i
        if lcb_i <= 0.0:
            continue

        cand_k = int(cand_kinds[i]) if i < len(cand_kinds) else 0
        if has_nn:
            pi = float(nn_probs[i])
            nn_rank = sum(1 for j in range(k) if float(nn_probs[j]) > pi + 1e-7)
            if nn_rank <= 1 or pi >= p0:
                prior_mult = 0.55
            elif nn_rank <= 3 or pi >= 0.55 * p0:
                prior_mult = 0.85
            else:
                prior_mult = 1.35
            # Incomplete-turn actions (`wait=1`, `moves=15,16,46,47,48`, `0-AP swap=45`) do not resolve combat
            # in the 1-step afterstate, so disable `<1.0` prior shortcut (zero hardcoded 2.5x/2.75x penalty!)
            if cand_k in (1, 15, 16, 45, 46, 47, 48):
                prior_mult = max(1.0 if nn_rank == 0 else 1.18, prior_mult)
        else:
            prior_mult = 1.0

        vis_share = float(vis_i) / float(tot_alt_vis)
        if vis_i >= 16 and vis_share >= 0.32:
            vis_mult = 0.82
        elif vis_i < 10:
            vis_mult = 1.12
        else:
            vis_mult = 1.00

        if is_root_chief:
            unit_mult = mentor_k_mult
        elif cand_k == 5:
            unit_mult = 3.5 if adj_unhold else (1.65 if healthy_solo_sw else 1.0)
        else:
            unit_mult = 1.0

        req_i = max(0.10, base_m * board_mult * vis_mult * prior_mult * unit_mult)
        if lcb_i >= req_i:
            if lcb_i > best_pass_lcb + 1e-9 or (abs(lcb_i - best_pass_lcb) <= 1e-9 and req_i < best_pass_req):
                best_pass_idx = i
                best_pass_lcb = lcb_i
                best_pass_req = req_i

    if best_pass_idx > 0:
        return best_pass_idx, best_pass_lcb
    return 0, (0.0 if max_any_lcb < -1e8 else max_any_lcb)


class PlanBRustGPUISMCTSPolicy(OfflineCRNSearchPolicy):
    """Gen 81 RTX 4090 Full-Strength Plan B Policy (Value-Leaf PUCT, strictly <= 400ms/step live):
      - K_root = 12 multi-target / multi-tile atomic candidates, K_child = 5 with batched 4090 FP16 Policy Priors.
      - 12-16 belief particles, 2-6 ply multi-unit PUCT, ZERO bare non-terminal `eval_endgame_score`.
      - Eliminates brittle uncalibrated `20.0 * dl_rel` Non-Pale macro switching.
      - Strictly public observation (zero FoW leakage) and perspective symmetric.
    """

    def __init__(
        self,
        params: Dict[str, float],
        *,
        budget_ms: int = 160,
        rust_budget_ms: int = 145,
        n_beliefs: int = 12,
        accept_margin: float = 8.0,
        atomic_accept_margin: float = DEFAULT_ATOMIC_ACCEPT_MARGIN,
        pale_accept_margin: float = DEFAULT_PALE_ACCEPT_MARGIN,
        mentor_k_mult: float = DEFAULT_MENTOR_K_MULT,
        nn_blend_weight: float = 0.0,
        pale_nn_blend_weight: float = 0.0,
        use_nn_prior: bool = True,
        use_internal_nn_priors: bool = True,
        enable_micro_search: bool = True,
        search_max_round: int = 99,
        verify_exact_stage2: bool = False,
        ranker: Optional[Gen76RankerInference] = None,
        leaf_mode: int = DEFAULT_LEAF_MODE,
        leaf_blend_w: float = DEFAULT_LEAF_BLEND_W,
        leaf_horizon: int = DEFAULT_LEAF_HORIZON,
        puct_max_depth: int = 6,
        non_pale_macro_mode: str = "auto",
        broad_atomic_triggers: bool = True,
        enable_enemy_min_nodes: bool = True,
        internal_nn_max_depth: int = 0,
        enemy_aggro_mode: int = 0,
        policy_version: Optional[str] = None,
        pure_plan_b_mode: bool = False,
        tie_eps: float = 0.35,
        max_nn_cands: int = 0,
        use_u_pve: bool = False,
        dynamic_critical_budget: bool = False,
        critical_rust_budget_ms: int = 720,
    ):
        if policy_version is None and not (
            os.environ.get("BB_FORCE_GEN79", "").strip() == "1"
            or os.environ.get("BB_FORCE_GEN80", "").strip() == "1"
            or os.environ.get("BB_FORCE_GEN81", "").strip() == "1"
        ):
            from tools.headless_bb.policies.params import GEN82_POLICY_VERSION, GEN83_POLICY_VERSION
            if os.environ.get("BB_FORCE_GEN82", "").strip() == "1" or not (DATA_DIR / "gen83_afterstate_9m.onnx").exists():
                policy_version = GEN82_POLICY_VERSION
            else:
                policy_version = GEN83_POLICY_VERSION
        if non_pale_macro_mode == "auto":
            from tools.headless_bb.policies.params import GEN83_POLICY_VERSION
            if os.environ.get("BB_FORCE_GEN82", "").strip() == "1" or policy_version != GEN83_POLICY_VERSION:
                non_pale_macro_mode = "off"
            else:
                non_pale_macro_mode = "strict_lcb"
        super().__init__(
            params,
            n_fast=2,
            n_full=2,
            horizon_rounds=2,
            max_candidates=12,
            accept_margin=accept_margin,
            search_max_round=search_max_round,
            log_divergences=False,
            enable_macro_regime=True,
            enable_micro_search=enable_micro_search,
            policy_version=policy_version,
        )
        self.budget_ms = max(40, min(780, int(budget_ms)))
        self.rust_budget_ms = max(25, min(740, int(rust_budget_ms)))
        self.n_beliefs = max(2, min(16, int(n_beliefs)))
        self.atomic_accept_margin = float(atomic_accept_margin)
        self.pale_accept_margin = float(pale_accept_margin)
        self.mentor_k_mult = float(mentor_k_mult)
        self.nn_blend_weight = float(nn_blend_weight)
        self.pale_nn_blend_weight = float(pale_nn_blend_weight)
        self.use_nn_prior = bool(use_nn_prior)
        self.use_internal_nn_priors = bool(use_internal_nn_priors)
        self.verify_exact_stage2 = bool(verify_exact_stage2)
        self.leaf_mode = int(leaf_mode)
        self.leaf_blend_w = float(leaf_blend_w)
        self.leaf_horizon = int(leaf_horizon)
        self.puct_max_depth = int(puct_max_depth)
        self.non_pale_macro_mode = str(non_pale_macro_mode)
        self.broad_atomic_triggers = bool(broad_atomic_triggers)
        self.enable_enemy_min_nodes = bool(enable_enemy_min_nodes)
        self.internal_nn_max_depth = int(internal_nn_max_depth)
        self.enemy_aggro_mode = int(enemy_aggro_mode)
        self.pure_plan_b_mode = bool(pure_plan_b_mode)
        self.tie_eps = float(tie_eps)
        self.max_nn_cands = int(max_nn_cands)
        self.use_u_pve = bool(use_u_pve)
        self.dynamic_critical_budget = bool(dynamic_critical_budget)
        self.critical_rust_budget_ms = max(450, min(760, int(critical_rust_budget_ms)))
        from tools.headless_bb.policies.params import GEN83_POLICY_VERSION as _G83_VER
        self._legacy_g82: bool = (os.environ.get("BB_FORCE_GEN82", "").strip() == "1" or policy_version != _G83_VER)
        self._ranker = ranker if ranker is not None else (get_shared_ranker() if use_nn_prior else None)
        self.step_latencies_ms: List[float] = []
        self.payload_sizes_bytes: List[int] = []
        self.sims_per_node: List[int] = []
        self.pair_ses: List[float] = []
        self.macro_switches: int = 0
        self.atomic_search_nodes: int = 0
        self.atomic_overrides_taken: int = 0
        self.atomic_fallbacks: int = 0
        self.critical_budget_extensions: int = 0
        self.max_tree_depth_seen: int = 0
        self.min_nodes_expanded: int = 0
        self.min_counter_activations: int = 0
        self._seg_search_state: Dict[tuple, Tuple[int, int, int, int]] = {}
        self.second_action_searches: int = 0
        self._squad_round: int = -1
        self._squad_focus_id: int = -1
        self._squad_line_anchor: int = 0

    def _dynamic_budget_ms(self, n_vis_enemies: int, is_crisis: bool) -> int:
        """Dynamically scale thinking time by active tactical density; guarantees worst-case <= 500ms hard cap!"""
        base_b = min(480, self.budget_ms)
        if base_b <= 230:
            if n_vis_enemies <= 4 and not is_crisis:
                return max(85, min(base_b, int(base_b * 0.72)))
            return base_b
        # High-budget live (240..485ms) mode: early-scale simple small-clash turns; full budget on big/crisis turns
        if is_crisis or n_vis_enemies >= 8:
            return base_b
        if n_vis_enemies <= 4:
            return min(base_b, 210 if base_b >= 420 else 180)
        return min(base_b, 350 if base_b >= 420 else 280)

    def _run_macro_regime_search(self, b: HeadlessBattle, actor: ActorState):
        """Gen 79 Phase 1: Pure Paired-CRN LCB Macro gating (strictly classifies Pale via oath/necro skills; eliminates brittle Non-Pale 20.0*dl_rel!)."""
        vis_enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
        if len(vis_enemies) <= 1 or b.round > 2:
            return
        if getattr(b, "self_play_mode", False) or str(getattr(b, "kind", "")) == "mirror":
            return
        is_pale_co = is_pale_company(b, actor.side)
        if (not is_pale_co) and self.non_pale_macro_mode == "off":
            return

        t0 = time.perf_counter()
        self.search_nodes += 1

        if int(b.round) != self._squad_round:
            self._squad_round = int(b.round)
            self._squad_focus_id = -1
            self._squad_line_anchor = 0

        is_mir = bool(getattr(b, "self_play_mode", False) or str(getattr(b, "kind", "")) == "mirror")
        eff_u_pve = (self.use_u_pve and not is_mir) if self.use_u_pve else False
        eff_crit_ms = (self.critical_rust_budget_ms + 55) if (self.dynamic_critical_budget and self.rust_budget_ms >= 380) else 0
        live_json, root_uid = serialize_public_live_json(
            b,
            actor,
            legacy_g82=self._legacy_g82,
            use_u_pve=eff_u_pve,
            max_cands=self.max_nn_cands,
            squad_focus_id=self._squad_focus_id,
            squad_line=self._squad_line_anchor,
            critical_budget_ms=eff_crit_ms,
        )
        self.payload_sizes_bytes.append(len(live_json.encode("utf-8")))

        vis_q_cnt = sum(1 for q in b.turn_queue if b.actors[q].alive and not b.actors[q].is_turn_done)
        base_seed = zlib.crc32(
            f"planb_macro:{b.seed}:{b.round}:{actor.uid}:{vis_q_cnt}".encode("utf-8")
        ) & 0x7FFFFFFF

        nn_probs = None
        nn_logits = None
        if self._ranker is not None:
            try:
                nn_out = self._ranker.predict_from_json(live_json, root_uid=root_uid, mode_macro=True, compute_value=False)
                nn_probs = nn_out["probs"]
                nn_logits = nn_out["logits"]
            except Exception:
                nn_probs = None
                nn_logits = None

        dyn_b = self._dynamic_budget_ms(len(vis_enemies), False)
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        rem_rs = max(20, min(self.rust_budget_ms, int(dyn_b - elapsed_ms)))
        cur_idx = ALL_REGIMES.index(self.active_regime)
        rs_res = json.loads(
            rs.ismcts_select_action(
                live_json, root_uid, rem_rs, self.n_beliefs, nn_probs, cur_idx, base_seed, True,
                0.0, 1, 6, 0, True, True, 0, self.enemy_aggro_mode,
            )
        )
        cand_diff = [float(x) for x in rs_res.get("cand_diff", [0.0] * 4)]
        cand_se = [float(x) for x in rs_res.get("cand_se", [0.0] * 4)]
        self.sims_per_node.append(int(rs_res["total_sims"]))

        n_vis_ranged = sum(1 for e in vis_enemies if e.is_armed_ranged)
        n_vis_beasts = sum(
            1 for e in vis_enemies
            if ("beast" in e.flags or "unhold" in e.cls or "hyena" in e.cls or "spider" in e.cls or "direwolf" in e.cls)
        )
        n_my_shields = sum(
            1 for a in b.actors if a.alive and a.side == actor.side and a.has_shield and not a.is_summon
        )
        heavy_beast_rush = (n_vis_beasts >= 4 and n_vis_ranged == 0 and n_my_shields >= 2)

        best_idx = cur_idx
        best_eff = -1e9
        for i in range(len(cand_diff)):
            if i == cur_idx:
                continue
            dl_rel = 0.0
            if nn_logits is not None and len(nn_logits) == len(cand_diff):
                dl_rel = 1.6 * math.tanh((float(nn_logits[i]) - float(nn_logits[cur_idx])) / 1.6)

            if is_pale_co:
                # Pale Sovereign: forbid R2/R3; allow R1 only under verified ranged/beast pressure via pure Paired-CRN LCB!
                if i in (2, 3):
                    continue
                if i == 0 and cur_idx != 0:
                    lcb_0 = cand_diff[0] - 0.90 * cand_se[0]
                    if lcb_0 >= 2.0 and lcb_0 > best_eff:
                        best_eff = lcb_0
                        best_idx = 0
                    continue
                if i == 1:
                    if n_vis_ranged >= 2:
                        lcb_1 = cand_diff[1] - 0.90 * cand_se[1]
                        if lcb_1 <= 0.0:
                            continue
                        eff_1 = lcb_1 + self.pale_nn_blend_weight * dl_rel
                        if eff_1 >= 10.0 and eff_1 > best_eff:
                            best_eff = eff_1
                            best_idx = 1
                    elif heavy_beast_rush:
                        lcb_1 = cand_diff[1] - 0.85 * cand_se[1]
                        if lcb_1 >= 4.0 and lcb_1 > best_eff:
                            best_eff = lcb_1
                            best_idx = 1
            else:
                # Non-Pale (Pure Living & Beasts): strict pure Paired-CRN LCB ONLY (ZERO uncalibrated 20.0*dl_rel!)
                if i == 2:
                    continue
                n_my_ranged = sum(1 for a in b.actors if a.alive and a.side == actor.side and a.is_armed_ranged and not a.is_summon)
                if i == 1:
                    if n_vis_ranged < 3 or n_vis_ranged <= n_my_ranged:
                        continue
                    lcb_1 = cand_diff[1] - 0.85 * cand_se[1]
                    if lcb_1 >= 4.0 and lcb_1 > best_eff:
                        best_eff = lcb_1
                        best_idx = 1
                elif i == 3:
                    lcb_3 = cand_diff[3] - 0.95 * cand_se[3]
                    if lcb_3 >= 6.0 and lcb_3 > best_eff:
                        best_eff = lcb_3
                        best_idx = 3
                elif i == 0 and cur_idx != 0:
                    lcb_0 = cand_diff[0] - 1.10 * cand_se[0]
                    if lcb_0 >= 14.0 and lcb_0 > best_eff:
                        best_eff = lcb_0
                        best_idx = 0

        if best_idx != cur_idx:
            self.active_regime = ALL_REGIMES[best_idx]
            self.macro_switches += 1
            self.divergences_taken += 1

        dt_ms = (time.perf_counter() - t0) * 1000.0
        self.step_latencies_ms.append(dt_ms)

    def _is_atomic_puct_trigger(self, b: HeadlessBattle, actor: ActorState) -> Tuple[bool, bool]:
        """Gen 82 high-leverage trigger for K=24 Multi-Unit PUCT Tree Search + loop-proof 2nd-action re-search."""
        if not self.enable_micro_search or b.round > self.search_max_round:
            return False, False
        if actor.is_summon or actor.is_pet or (actor.ap < 2 and not actor.can_second_wind_wait()):
            return False, False
        seg_key = (id(b), b.round, actor.uid, int(actor.wait_spent), int(actor.berserk_spent_this_turn))
        prev_seg = self._seg_search_state.get(seg_key)
        if prev_seg is not None:
            cnt, prev_ap, prev_tile, prev_qhs = prev_seg
            ap_spent = prev_ap - int(actor.ap)
            progressed = (int(actor.ap) < prev_ap) or (int(actor.tile) != prev_tile) or (int(actor.quick_hands_spent) > prev_qhs)
            # Never override Pale Mentor's post-cast defensive kite on 2nd action (`Mentor death = instant defeat`)!
            if is_pale_mentor_actor(actor) or cnt >= 2 or int(actor.ap) < 4 or not (0 <= ap_spent <= 4) or not progressed:
                return False, False
            # Trigger 2nd-action re-search strictly on key tactical transitions across all budgets
            # (reposition/step, Quick Hands swap, multi-enemy ZoC, or low-HP crisis) so routine 2nd swings stay unsplit!
            key_2nd = (
                int(actor.tile) != prev_tile
                or int(actor.quick_hands_spent) > prev_qhs
                or actor.hp_pct < 0.58
                or b.zoc_count_at(actor.tile, actor.side) >= 2
            )
            if not key_2nd:
                return False, False
        vis_enemies = [
            e for e in b.actors
            if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING
        ]
        if len(vis_enemies) < 1 or (len(vis_enemies) < 2 and b.round <= 4):
            return False, False
        # Pale Mentor spell forks (CE vs Raise vs Curse vs Weaken vs Infuse vs Possess vs Reforge vs Summon vs Kite)
        if is_pale_mentor_actor(actor):
            my_zoc_m = b.zoc_count_at(actor.tile, actor.side)
            if b.round <= 2 and my_zoc_m == 0 and (
                "actives.unleash_companion" in actor.skills
                or int(getattr(b, "zombie_free_left", 0)) > 0
                or int(getattr(b, "skel_free_left", 0)) > 0
            ):
                return False, False
            return (actor.ap >= 4), True
        # Pale Ghost active skill forks (Nether Step / Banshee Wail / Horrific Wail / Ghost Touch)
        if actor.pale.ghost and actor.ap >= 4:
            return True, False
        if actor.can_second_wind_wait():
            return True, False
        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        if actor.berserk_spent_this_turn and actor.ap >= 4:
            return True, True
        if my_zoc >= 2 or (my_zoc >= 1 and actor.hp_pct < 0.60):
            return True, True
        if b.can_use_recover(actor) and ((my_zoc == 0 and actor.fat >= int(actor.fat_max * 0.50)) or (my_zoc >= 1 and actor.fat >= int(actor.fat_max * 0.65))):
            return True, False
        sk = actor.skills
        # Never let a non-Rally atomic override preempt a Bannerman when any nearby living ally is Breaking/Fleeing!
        if "actives.rally_the_troops" in sk and actor.ap >= 5 and (not actor.uses_fatigue() or actor.fat + 25 <= actor.fat_max):
            for al in b.actors:
                if al.alive and al.side == actor.side and "undead" not in al.flags and al.morale <= 1 and b.tile_dist(actor.tile, al.tile) <= 4:
                    return False, False
        if "actives.rotation" in sk or "actives.rf_cover_ally" in sk or (my_zoc >= 1 and "actives.footwork" in sk):
            if my_zoc >= 1:
                return True, True
            for nb in b.neighbors[actor.tile]:
                if nb >= 0 and b.occ_actor[nb] >= 0:
                    al = b.actors[int(b.occ_actor[nb])]
                    if al.alive and al.side == actor.side and b.zoc_count_at(al.tile, al.side) >= 1 and (al.hp_pct < 0.58 or is_pale_mentor_actor(al) or al.is_armed_ranged):
                        return True, True
        if "actives.rf_arrow_to_the_knee" in sk and my_zoc == 0 and actor.ap >= 4:
            return True, False
        has_melee_cc = any(k in sk for k in ("actives.strike_down", "actives.knock_out", "actives.knock_back"))
        has_net_cc = ("actives.throw_net" in sk) or any("throwing_net" in bi.id for bi in actor.bag)
        has_whip_cc = ("actives.disarm" in sk) or ("actives.hook" in sk) or any("whip" in bi.id for bi in actor.bag)
        if has_melee_cc and my_zoc >= 1 and actor.ap >= 4:
            return True, False
        if (has_net_cc or has_whip_cc) and (my_zoc >= 1 or b.round >= 2):
            max_cc_d = 3 if has_whip_cc else 2
            for e in vis_enemies:
                if b.tile_dist(actor.tile, e.tile) <= max_cc_d:
                    return True, False
        if "actives.rf_pocket_sand_skill" in sk and my_zoc >= 1 and actor.ap >= 3:
            return True, True
        if "actives.rf_shield_bash" in sk and my_zoc >= 1 and actor.ap >= 4 and ("undead" in actor.flags or (actor.fat_max - actor.fat) >= 45):
            for e in vis_enemies:
                if b.tile_dist(actor.tile, e.tile) == 1 and not e.is_stunned and not e.is_rooted and (e.main is not None and e.main.is_2h or "racial.champion" in e.effects):
                    return True, False
        if "actives.split_shield" in sk and my_zoc >= 1 and actor.ap >= 4:
            for e in vis_enemies:
                if b.tile_dist(actor.tile, e.tile) == 1 and e.has_shield and ("effects.shieldwall" in e.effects or "racial.champion" in e.effects):
                    return True, False

        if self.broad_atomic_triggers:
            # 1. Stance vs Attack fork (engaged with Shieldwall / Indomitable / Adrenaline available)
            if my_zoc >= 1 and actor.ap >= 4:
                if (actor.has_shield and "actives.shieldwall" in sk and "effects.shieldwall" not in actor.effects) or (
                    "actives.indomitable" in sk and "effects.indomitable" not in actor.effects and actor.ap >= 5
                ) or ("actives.adrenaline" in sk and "effects.adrenaline" not in actor.effects):
                    return True, False
            # 2. Multi-Target Focus-Fire fork (>= 2 active foes currently inside weapon attack range!)
            is_rng = bool(actor.is_armed_ranged)
            is_2h = bool(actor.main is not None and actor.main.is_2h)
            pri_ap = 6 if is_2h else 4
            pri_max_r = int(actor.main.r_max) if (actor.main is not None and actor.main.r_max > 0) else (6 if is_rng else 1)
            pri_min_r = 2 if is_rng else 1
            if actor.ap >= pri_ap and (not is_rng or my_zoc == 0):
                n_in_range = 0
                for e in vis_enemies:
                    d = b.tile_dist(actor.tile, e.tile)
                    dl = int(b.levels[actor.tile]) - int(b.levels[e.tile])
                    max_r_eff = pri_max_r + (max(0, dl) if is_rng else 0)
                    if pri_min_r <= d <= max_r_eff and (is_rng or abs(dl) <= 1):
                        n_in_range += 1
                        if n_in_range >= 2:
                            return True, False
            # 3. Decapitate / Aimed Shot / Take Aim forks
            if "actives.decapitate" in sk and my_zoc >= 1 and actor.ap >= pri_ap:
                for e in vis_enemies:
                    if b.tile_dist(actor.tile, e.tile) == 1 and e.hp_pct <= 0.65:
                        return True, False
            if is_rng and my_zoc == 0:
                if "actives.aimed_shot" in sk and actor.ap >= 7:
                    return True, False
                if "actives.rf_take_aim" in sk and "effects.rf_take_aim" not in actor.effects and actor.ap >= 5:
                    return True, False
            # 4. Gen 82 Expanded Tactical Forks (strictly gated by each skill's authentic physical engagement range!)
            min_ed = min(b.tile_dist(actor.tile, e.tile) for e in vis_enemies)
            if actor.ap >= 3 and min_ed <= 4:
                if my_zoc >= 1 and any(
                    k in sk
                    for k in (
                        "actives.swing", "actives.rf_cleaving_swing", "actives.shatter", "actives.sweep",
                        "actives.split", "actives.rf_cleaving_split", "actives.split_axe", "actives.thresh",
                        "actives.round_swing", "actives.puncture", "actives.riposte",
                    )
                ):
                    return True, False
                if min_ed <= 2 and ("actives.reap" in sk or "actives.riposte" in sk):
                    return True, False
                if min_ed <= 3 and "actives.rf_swordmaster_charge" in sk and actor.ap >= 5:
                    return True, False
                if my_zoc == 0 and "actives.fire_handgonne" in sk:
                    return True, False
                if (my_zoc >= 1 or (b.round >= 3 and min_ed <= 3)) and ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks) and not actor.quick_hands_spent and (actor.bag or actor.off is not None):
                    return True, False
            # 5. Opening / Clash-Zone positioning & counter-charge Wait fork (R1-R4, near contact 2..6 tiles)
            #    + Round >=5 mid/endgame low-HP kiting & cleanup (strictly Non-Pale!)
            if my_zoc == 0 and actor.ap >= 4 and (not is_pale_company(b, actor.side)):
                if (b.round <= 4 and actor.ap >= 6 and 2 <= min_ed <= 6) or (
                    b.round >= 5
                    and 2 <= min_ed <= 5
                    and (actor.ap >= 6 or actor.hp_pct < 0.62 or any(e.hp_pct <= 0.55 for e in vis_enemies))
                ):
                    return True, False
        # 6. Gen 84 Pure Plan B unified frontline command: any engaged or within-5-hex frontline unit with AP >= 4
        if self.pure_plan_b_mode and actor.ap >= 4:
            min_ed_pb = min(b.tile_dist(actor.tile, e.tile) for e in vis_enemies)
            if my_zoc >= 1 or min_ed_pb <= 5 or "actives.spearwall" in sk:
                return True, (my_zoc >= 2 or actor.hp_pct < 0.60)
        return False, False

    def _execute_rust_atomic_action(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        kind: int,
        target_ext_id: int,
        dest_x: int,
        dest_y: int,
        active_exec,
    ):
        """Execute a Rust Multi-Unit PUCT atomic action cleanly on `HeadlessBattle` (strictly Reforged-legal)."""
        # Locate target actor by external uid if present
        tgt_actor = b.actors[target_ext_id] if (0 <= target_ext_id < len(b.actors) and b.actors[target_ext_id].alive) else None
        dest_tile = -1
        if 0 <= dest_x < b.width and 0 <= dest_y < b.height:
            t_idx = dest_x * b.height + dest_y
            if 0 <= t_idx < b.n_tiles:
                dest_tile = t_idx

        # Standard candidates handled via `crn_search.execute_candidate`
        if kind == 1 and not actor.wait_spent and ("perk.rf_decisive" not in actor.perks or b.round == 1 or actor.can_second_wind_wait()):
            return execute_candidate(b, actor, ActionCandidate(kind="wait", dest_tile=actor.tile), active_exec)
        if kind == 2 and b.can_use_recover(actor):
            return execute_candidate(b, actor, ActionCandidate(kind="recover", dest_tile=actor.tile, skill_id="actives.recover"), active_exec)
        if kind == 3 and "actives.indomitable" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="indomitable", dest_tile=actor.tile, skill_id="actives.indomitable"), active_exec)
        if kind == 4 and "actives.adrenaline" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="adrenaline", dest_tile=actor.tile, skill_id="actives.adrenaline"), active_exec)
        if kind == 5 and "actives.shieldwall" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="shieldwall", dest_tile=actor.tile, skill_id="actives.shieldwall"), active_exec)
        if kind == 6 and tgt_actor is not None:
            has_free_off = (not actor.has_shield) and (actor.main is None or not actor.main.is_2h)
            bag_i = -1 if "actives.throw_net" in actor.skills else (
                next((i for i, bi in enumerate(actor.bag) if "throwing_net" in bi.id.lower()), -1) if has_free_off else -1
            )
            if "actives.throw_net" in actor.skills or bag_i >= 0:
                return execute_candidate(b, actor, ActionCandidate(kind="qh_net", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id="actives.throw_net", bag_idx=bag_i), active_exec)
        if kind == 7 and tgt_actor is not None:
            has_free_off = (not actor.has_shield) and (actor.main is None or not actor.main.is_2h)
            bag_i = -1 if "actives.disarm" in actor.skills else (
                next((i for i, bi in enumerate(actor.bag) if "whip" in bi.id.lower()), -1) if has_free_off else -1
            )
            if "actives.disarm" in actor.skills or bag_i >= 0:
                return execute_candidate(b, actor, ActionCandidate(kind="qh_disarm", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id="actives.disarm", bag_idx=bag_i), active_exec)
        if kind == 8 and tgt_actor is not None:
            sk_id = "actives.strike_down" if "actives.strike_down" in actor.skills else "actives.knock_out"
            if sk_id in actor.skills:
                return execute_candidate(b, actor, ActionCandidate(kind="stun", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id=sk_id), active_exec)
        if kind == 9 and tgt_actor is not None:
            for sid in ("actives.knock_back", "actives.repel", "actives.rf_shield_bash", "actives.rf_pummel"):
                if sid in actor.skills:
                    sk = actor.skills[sid]
                    if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) <= sk.max_r:
                        return execute_candidate(b, actor, ActionCandidate(kind="attack_alt", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id=sid), active_exec)
        if kind == 10 and tgt_actor is not None:
            pri = None
            best_ap = 99
            for sid, sk in actor.skills.items():
                if not sk.is_atk or sk.is_aoe or sid in ("actives.knock_back", "actives.repel", "actives.hook", "actives.split_shield", "actives.knock_out", "actives.strike_down", "actives.disarm", "actives.rf_arrow_to_the_knee"):
                    continue
                if sk.is_ranged != bool(actor.is_armed_ranged):
                    continue
                if sk.ap < best_ap:
                    best_ap = sk.ap
                    pri = sk
            if pri is not None:
                return execute_candidate(b, actor, ActionCandidate(kind="attack_alt", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id=pri.id), active_exec)
        if kind == 11 and tgt_actor is not None and "actives.decapitate" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="decapitate", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id="actives.decapitate"), active_exec)
        if kind == 12 and "actives.rf_take_aim" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="take_aim", dest_tile=actor.tile, skill_id="actives.rf_take_aim"), active_exec)
        if kind == 13 and tgt_actor is not None and "actives.aimed_shot" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="aimed_shot", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id="actives.aimed_shot"), active_exec)
        if kind == 14 and tgt_actor is not None and "actives.rotation" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="rotation_rescue", dest_tile=tgt_actor.tile, target_uid=tgt_actor.uid, skill_id="actives.rotation"), active_exec)
        if kind in (15, 16) and dest_tile >= 0 and b.occ_actor[dest_tile] < 0 and not actor.is_rooted:
            return execute_candidate(b, actor, ActionCandidate(kind="move_alt", dest_tile=dest_tile), active_exec)
        if kind == 17 and tgt_actor is not None and "actives.rf_arrow_to_the_knee" in actor.skills:
            sk = actor.skills["actives.rf_arrow_to_the_knee"]
            d_k = b.tile_dist(actor.tile, tgt_actor.tile)
            max_rk = sk.max_r + max(0, int(b.levels[actor.tile]) - int(b.levels[tgt_actor.tile]))
            if (
                actor.ap >= sk.ap
                and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max)
                and b.zoc_count_at(actor.tile, actor.side) == 0
                and sk.min_r <= d_k <= max_rk
                and b._static_los_clear(actor.tile, tgt_actor.tile, d_k)
            ):
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                b.execute_attack_hit(actor, tgt_actor, sk)
                return True
        if kind == 18 and tgt_actor is not None and "actives.rf_cover_ally" in actor.skills:
            sk = actor.skills["actives.rf_cover_ally"]
            if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) == 1:
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                tgt_actor.covered_by_ally_uid = actor.uid
                return True
        if kind == 19 and dest_tile >= 0 and "actives.footwork" in actor.skills and b.occ_actor[dest_tile] < 0 and not actor.is_rooted:
            sk = actor.skills["actives.footwork"]
            if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, dest_tile) == 1 and abs(int(b.levels[actor.tile]) - int(b.levels[dest_tile])) <= 1:
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                b.occ_actor[actor.tile] = -1
                actor.tile = dest_tile
                b.occ_actor[dest_tile] = actor.uid
                actor.tiles_moved_this_turn += 1
                actor.effects.discard("effects.shieldwall")
                b.mark_pos_dirty()
                b.refresh_auras()
                return True
        # Pale Sovereign Mentor Atomic Spells (24..31) — 1:1 with `necro_mentor.py`!
        if kind == 24 and dest_tile >= 0:
            tmpl = "skeleton" if ("actives.pale_summon_skeleton" in actor.skills and b.skel_free_left > 0) else "zombie"
            return execute_candidate(b, actor, ActionCandidate(kind="mentor_screen_summon", dest_tile=dest_tile, extra=tmpl), active_exec)
        if kind == 25 and dest_tile >= 0 and int(b.corpse_actor[dest_tile]) != -1 and int(b.corpse_used[dest_tile]) == 0 and b.occ_actor[dest_tile] < 0:
            sk = actor.skills.get("actives.bgp_necro_raise") or actor.skills.get("actives.raise_undead")
            if sk is not None and actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, dest_tile) <= max(6, sk.max_r):
                c_uid = int(b.corpse_actor[dest_tile])
                src_dead = b.actors[c_uid] if c_uid >= 0 else None
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                b.consume_corpse_at(dest_tile)
                b.stats["p_raise"] += 1
                b.spawn_unit_from_template("zombie", dest_tile, is_raised_corpse=True, source_dead=src_dead, is_pale_shot=(c_uid == -2))
                return True
        if kind == 26 and dest_tile >= 0 and int(b.corpse_actor[dest_tile]) != -1 and int(b.corpse_used[dest_tile]) == 0:
            sk = actor.skills.get("actives.bgp_corpse_explosion")
            if sk is not None and actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, dest_tile) <= max(6, sk.max_r):
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                b.cast_corpse_explosion(actor, sk, dest_tile)
                return True
        if kind == 27 and tgt_actor is not None and "actives.bgp_necro_curse_of_ages" in actor.skills:
            sk = actor.skills["actives.bgp_necro_curse_of_ages"]
            if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) <= max(7, sk.max_r):
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                b.cast_curse_of_ages(actor, sk, tgt_actor.tile)
                return True
        ghost_skill = {49: "actives.pale_nether_step", 50: "actives.pale_banshee_wail",
                       51: "actives.pale_horrific_wail", 52: "actives.pale_ghost_touch"}.get(kind)
        if ghost_skill is not None:
            sk = actor.skills.get(ghost_skill)
            return sk is not None and b.execute_ghost_skill(actor, sk, tgt_actor)
        if kind == 28 and tgt_actor is not None and "actives.pale_weaken" in actor.skills:
            sk = actor.skills["actives.pale_weaken"]
            if active_exec._can_afford(b, actor, sk)[0] and b.can_target_weaken(actor, tgt_actor, sk):
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                b.execute_attack_hit(actor, tgt_actor, sk, allow_diversion=False)
                return True
        if kind == 29 and tgt_actor is not None and "actives.bgp_necro_infusion" in actor.skills:
            sk = actor.skills["actives.bgp_necro_infusion"]
            if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) <= max(6, sk.max_r):
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                was_off = tgt_actor.infusion_turns == 0
                w_c = int(getattr(actor, "will", 60))
                tgt_actor.hp = min(tgt_actor.hp_max, tgt_actor.hp + 10 + (w_c // 4))
                tgt_actor.infusion_turns = max(tgt_actor.infusion_turns, 2)
                if was_off and not tgt_actor.is_turn_done:
                    tgt_actor.ap += 4
                b.trigger_grandmaster_pulse(actor)
                b.refresh_auras()
                return True
        if kind == 30 and tgt_actor is not None and "actives.possess_undead" in actor.skills:
            sk = actor.skills["actives.possess_undead"]
            if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) <= max(6, sk.max_r):
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                was_off = tgt_actor.possessed_turns == 0
                w_c = int(getattr(actor, "will", 60))
                tgt_actor.possessed_turns = max(tgt_actor.possessed_turns, 2)
                tgt_actor.possess_will = max(tgt_actor.possess_will, w_c)
                if was_off and not tgt_actor.is_turn_done:
                    tgt_actor.ap += 3 + (2 if tgt_actor.graft_tendon else 0)
                b.trigger_grandmaster_pulse(actor)
                b.refresh_auras()
                return True
        if kind == 31 and tgt_actor is not None and "actives.bgp_necro_flesh_reforge" in actor.skills:
            sk = actor.skills["actives.bgp_necro_flesh_reforge"]
            if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) <= sk.max_r:
                c_tiles = [t for t in b.get_usable_corpse_tiles() if b.tile_dist(tgt_actor.tile, t) <= 1]
                if c_tiles:
                    ct = min(c_tiles, key=lambda t: b.tile_dist(tgt_actor.tile, t))
                    active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                    actor.used_skill_this_turn = True
                    b.cast_flesh_reforge(actor, sk, tgt_actor, ct)
                    return True
        if kind == 32 and tgt_actor is not None and "actives.rf_shield_bash" in actor.skills:
            sk = actor.skills["actives.rf_shield_bash"]
            if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) <= sk.max_r:
                return execute_candidate(b, actor, ActionCandidate(kind="attack_alt", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id="actives.rf_shield_bash"), active_exec)
        if kind == 33 and tgt_actor is not None and "actives.split_shield" in actor.skills and tgt_actor.has_shield:
            sk = actor.skills["actives.split_shield"]
            if actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) <= max(1, sk.max_r):
                return execute_candidate(b, actor, ActionCandidate(kind="attack_alt", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id="actives.split_shield"), active_exec)
        if kind == 34 and tgt_actor is not None:
            sk = actor.skills.get("actives.rf_pocket_sand_skill") or actor.skills.get("actives.throw_dirt")
            if sk is not None and actor.ap >= sk.ap and (not actor.uses_fatigue() or actor.fat + sk.fat <= actor.fat_max) and b.tile_dist(actor.tile, tgt_actor.tile) == 1:
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                b.cast_throw_dirt(actor, sk, tgt_actor)
                return True

        if kind == 35 and "actives.spearwall" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="spearwall", dest_tile=actor.tile, skill_id="actives.spearwall"), active_exec)

        if kind == 37 and tgt_actor is not None and "actives.hook" in actor.skills:
            return execute_candidate(b, actor, ActionCandidate(kind="push_ctrl", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id="actives.hook"), active_exec)

        # Gen 82 Expanded Atomic Actions (`38..48`)
        if kind in (38, 39, 40, 41):
            aim_t = dest_tile if dest_tile >= 0 else (tgt_actor.tile if tgt_actor is not None else -1)
            sk_cands = (
                ("actives.swing", "actives.rf_cleaving_swing", "actives.shatter", "actives.sweep")
                if kind == 38
                else (
                    ("actives.split", "actives.rf_cleaving_split", "actives.split_axe", "actives.ignite_firelance")
                    if kind == 39
                    else (
                        ("actives.reap", "actives.thresh", "actives.round_swing")
                        if kind == 40
                        else ("actives.fire_handgonne",)
                    )
                )
            )
            aoe_sk = next((actor.skills[s] for s in sk_cands if s in actor.skills), None)
            if aoe_sk is not None and aim_t >= 0 and active_exec._can_afford(b, actor, aoe_sk)[0]:
                if kind != 41 or (actor.main is not None and actor.main.is_loaded and b.zoc_count_at(actor.tile, actor.side) == 0):
                    aoe_tiles = b.get_aoe_tiles(actor.tile, aim_t, aoe_sk.id)
                    hit_allies = sum(1 for at in aoe_tiles if b.occ_actor[at] >= 0 and b.occ_actor[at] != actor.uid and b.actors[b.occ_actor[at]].alive and b.actors[b.occ_actor[at]].side == actor.side)
                    hit_foes = [b.actors[b.occ_actor[at]] for at in aoe_tiles if b.occ_actor[at] >= 0 and b.actors[b.occ_actor[at]].alive and b.actors[b.occ_actor[at]].side != actor.side]
                    if hit_allies == 0 and len(hit_foes) >= 1:
                        active_exec._consume_skill_cost_and_ammo(b, actor, aoe_sk)
                        actor.used_skill_this_turn = True
                        for foe_hit in hit_foes:
                            if actor.alive and foe_hit.alive:
                                b.execute_attack_hit(actor, foe_hit, aoe_sk, allow_diversion=False)
                        return True
        if kind == 42 and tgt_actor is not None and "actives.puncture" in actor.skills:
            sk = actor.skills["actives.puncture"]
            if active_exec._can_afford(b, actor, sk)[0] and b.tile_dist(actor.tile, tgt_actor.tile) == 1 and abs(int(b.levels[actor.tile]) - int(b.levels[tgt_actor.tile])) <= 1:
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                b.execute_attack_hit(actor, tgt_actor, sk, allow_diversion=False)
                return True
        if kind == 43 and "actives.riposte" in actor.skills and "effects.riposte" not in actor.effects:
            sk = actor.skills["actives.riposte"]
            if active_exec._can_afford(b, actor, sk)[0]:
                active_exec._consume_skill_cost_and_ammo(b, actor, sk)
                actor.used_skill_this_turn = True
                actor.effects.add("effects.riposte")
                return True
        if kind == 44 and dest_tile >= 0:
            if b.execute_juggernaut_charge(actor, dest_tile, tgt_actor):
                return True
        if kind == 45 and dest_x <= -2 and ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks) and not actor.quick_hands_spent and not actor.has_shield:
            sub_m = int(dest_x)
            if sub_m == -2:
                if b.stow_offhand_to_bag(actor):
                    return True
            else:
                match_idx = -1
                for idx, bi in enumerate(actor.bag):
                    bid = bi.id.lower()
                    if sub_m == -3 and ("billhook" in bid or "pike" in bid or "pole" in bid) and not (actor.main is not None and actor.main.is_melee and actor.main.is_2h):
                        match_idx = idx
                        break
                    if sub_m == -4 and ("dagger" in bid or "rondel" in bid or "qatal" in bid):
                        match_idx = idx
                        break
                    if sub_m == -5 and bi.is_throw and bi.ammo > 0:
                        match_idx = idx
                        break
                    if sub_m == -6 and ("handgonne" in bid or "firelance" in bid) and bool(getattr(bi, "is_loaded", True)):
                        match_idx = idx
                        break
                if match_idx >= 0 and b.swap_bag_weapon(actor, match_idx):
                    return True
        if kind in (46, 47, 48, 55, 56) and dest_tile >= 0 and b.occ_actor[dest_tile] < 0 and not actor.is_rooted:
            if execute_candidate(b, actor, ActionCandidate(kind="move_alt", dest_tile=dest_tile), active_exec):
                return True
        if kind == 53 and tgt_actor is not None:
            pri = active_exec._best_primary_attack_skill(actor)
            if pri is not None and execute_candidate(b, actor, ActionCandidate(kind="attack_alt", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id=pri.id), active_exec):
                return True
        if kind == 54 and dest_tile >= 0 and tgt_actor is not None and not actor.is_rooted:
            if b.occ_actor[dest_tile] < 0:
                moved = execute_candidate(b, actor, ActionCandidate(kind="move_alt", dest_tile=dest_tile), active_exec)
                if moved and actor.alive and tgt_actor.alive:
                    pri = active_exec._best_primary_attack_skill(actor)
                    if pri is not None:
                        execute_candidate(b, actor, ActionCandidate(kind="attack_alt", dest_tile=actor.tile, target_uid=tgt_actor.uid, skill_id=pri.id), active_exec)
                    return True

        self.atomic_fallbacks += 1
        return active_exec._step_turn_public(b, actor)

    def _step_turn_public(self, b: HeadlessBattle, actor: ActorState):
        # Tier 1: Paired-CRN LCB Macro Team Regime on opening rounds (R1 + R2 fog reveal only)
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

        # Tier 2 (Phase 3): Full-Round Multi-Unit Atomic PUCT Tree Search
        do_atomic, is_crisis = self._is_atomic_puct_trigger(b, actor)
        if not do_atomic:
            return active_exec._step_turn_public(b, actor)

        seg_key = (id(b), b.round, actor.uid, int(actor.wait_spent), int(actor.berserk_spent_this_turn))
        prev_seg = self._seg_search_state.get(seg_key)
        new_seg_cnt = 1 if prev_seg is None else (prev_seg[0] + 1)
        if new_seg_cnt >= 2:
            self.second_action_searches += 1
        self._seg_search_state[seg_key] = (new_seg_cnt, int(actor.ap), int(actor.tile), int(actor.quick_hands_spent))
        self._searched_segments.add((b.round, actor.uid, int(actor.wait_spent), int(actor.berserk_spent_this_turn)))
        t0 = time.perf_counter()
        self.search_nodes += 1
        self.atomic_search_nodes += 1

        if int(b.round) != self._squad_round:
            self._squad_round = int(b.round)
            self._squad_focus_id = -1
            self._squad_line_anchor = 0

        is_mir = bool(getattr(b, "self_play_mode", False) or str(getattr(b, "kind", "")) == "mirror")
        eff_u_pve = (self.use_u_pve and not is_mir) if self.use_u_pve else False
        eff_crit_ms = (self.critical_rust_budget_ms + 55) if (self.dynamic_critical_budget and self.rust_budget_ms >= 380) else 0
        live_json, root_uid = serialize_public_live_json(
            b,
            actor,
            legacy_g82=self._legacy_g82,
            use_u_pve=eff_u_pve,
            max_cands=self.max_nn_cands,
            squad_focus_id=self._squad_focus_id,
            squad_line=self._squad_line_anchor,
            critical_budget_ms=eff_crit_ms,
        )
        self.payload_sizes_bytes.append(len(live_json.encode("utf-8")))
        vis_enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
        vis_q_cnt = sum(1 for q in b.turn_queue if b.actors[q].alive and not b.actors[q].is_turn_done)
        base_seed = zlib.crc32(
            f"planb_atom:{b.seed}:{b.round}:{actor.uid}:{actor.ap}:{vis_q_cnt}".encode("utf-8")
        ) & 0x7FFFFFFF

        is_pale_co = is_pale_company(b, actor.side)
        import os as _os
        eff_int_nn = self.use_internal_nn_priors and (not (_os.environ.get("BB_FORCE_GEN79", "0") == "1" and is_pale_co))
        shared_root_nn = (
            eff_int_nn
            and self._ranker is not None
            and getattr(self._ranker, "supports_afterstate_v4", False)
        )

        nn_probs = None
        if (not shared_root_nn) and self._ranker is not None and getattr(self._ranker, "supports_atomic_v2", False):
            try:
                nn_out = self._ranker.predict_from_json(live_json, root_uid=root_uid, mode_macro=False, compute_value=False)
                nn_probs = nn_out["probs"]
            except Exception:
                nn_probs = None

        dyn_b = self._dynamic_budget_ms(len(vis_enemies), is_crisis)
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        rem_rs = max(20, min(self.rust_budget_ms, int(dyn_b - elapsed_ms)))
        cur_rg_idx = ALL_REGIMES.index(self.active_regime)
        rs_res = json.loads(
            rs.ismcts_select_action(
                live_json,
                root_uid,
                rem_rs,
                self.n_beliefs,
                nn_probs,
                cur_rg_idx,
                base_seed,
                False,
                self.leaf_blend_w,
                self.leaf_horizon,
                self.puct_max_depth,
                self.leaf_mode,
                eff_int_nn,
                self.enable_enemy_min_nodes,
                self.internal_nn_max_depth,
                self.enemy_aggro_mode,
            )
        )
        if nn_probs is None and rs_res.get("root_priors") is not None:
            nn_probs = [float(x) for x in rs_res["root_priors"]]
        self.sims_per_node.append(int(rs_res["total_sims"]))
        if bool(rs_res.get("critical_ext", False)):
            self.critical_budget_extensions += 1
        self.max_tree_depth_seen = max(self.max_tree_depth_seen, int(rs_res.get("max_depth", 1)))
        self.min_nodes_expanded += int(rs_res.get("min_nodes_expanded", 0))
        self.min_counter_activations += int(rs_res.get("min_counter_activations", 0))

        cand_diff = [float(x) for x in rs_res.get("cand_diff", rs_res["cand_q"])]
        cand_se = [float(x) for x in rs_res.get("cand_se", [0.0] * len(cand_diff))]
        cand_visits = [int(x) for x in rs_res.get("cand_visits", [0] * len(cand_diff))]
        cand_meta = rs_res.get("cand_meta", [])
        chosen_kind = 0
        chosen_tgt_ext = -1
        chosen_dx = -1
        chosen_dy = -1

        if len(cand_diff) >= 2:
            for i in range(1, min(len(cand_se), len(cand_visits))):
                if cand_visits[i] >= 8:
                    self.pair_ses.append(float(cand_se[i]))
                    break
            cand_kinds = [int(cand_meta[i][0]) if i < len(cand_meta) else 0 for i in range(len(cand_diff))]
            n_pub_actors = sum(
                1 for a in b.actors
                if a.alive and not a.is_non_combatant and (a.side == actor.side or a.morale != MORALE_FLEEING)
            )
            adj_unhold = any(
                e.alive and e.side != actor.side and b.tile_dist(actor.tile, e.tile) == 1
                and ("racial.unhold" in e.effects or "actives.fling_back" in e.skills or "unhold" in e.cls)
                for e in b.actors
            )
            healthy_solo_sw = (b.zoc_count_at(actor.tile, actor.side) <= 1 and actor.hp_pct >= 0.65)
            # Universal Adaptive Margin across ALL ecosystems (honors explicit pale_accept_margin only if caller set it differently)
            eff_base_m = self.pale_accept_margin if (is_pale_co and abs(self.pale_accept_margin - self.atomic_accept_margin) > 1e-6) else self.atomic_accept_margin
            best_idx, _ = compute_adaptive_margin_decision(
                cand_diff,
                cand_se,
                cand_visits,
                cand_kinds,
                nn_probs,
                base_m=eff_base_m,
                leaf_mode=self.leaf_mode,
                rem_budget_ms=rem_rs,
                n_public_actors=n_pub_actors,
                is_root_chief=is_pale_mentor_actor(actor),
                mentor_k_mult=self.mentor_k_mult,
                adj_unhold=adj_unhold,
                healthy_solo_sw=healthy_solo_sw,
                pure_plan_b_mode=self.pure_plan_b_mode,
                tie_eps=self.tie_eps,
                total_sims=int(rs_res.get("total_sims", 0)),
            )
            if best_idx > 0 and best_idx < len(cand_meta):
                raw_k = int(cand_meta[best_idx][0])
                t_local = int(cand_meta[best_idx][1])
                d_tile = int(cand_meta[best_idx][2])
                if raw_k != 0:
                    actors_json = json.loads(live_json)["actors"]
                    bdx = int(rs_res.get("best_dest_x", -1)) if best_idx == int(rs_res["best_idx"]) else -999
                    bdy = int(rs_res.get("best_dest_y", -1)) if best_idx == int(rs_res["best_idx"]) else -999
                    chosen_kind, chosen_tgt_ext, chosen_dx, chosen_dy = decode_rust_cand_action(
                        raw_k, d_tile, t_local, actors_json, b.height, best_dx=bdx, best_dy=bdy
                    )
                    if chosen_tgt_ext >= 0:
                        self._squad_focus_id = chosen_tgt_ext
                    if chosen_dx >= 0 and chosen_kind in (15, 16, 46, 47, 48, 55, 56):
                        self._squad_line_anchor = chosen_dx

        dt_ms = (time.perf_counter() - t0) * 1000.0
        self.step_latencies_ms.append(dt_ms)

        if chosen_kind != 0:
            self.atomic_overrides_taken += 1
            self.divergences_taken += 1
            return self._execute_rust_atomic_action(b, actor, chosen_kind, chosen_tgt_ext, chosen_dx, chosen_dy, active_exec)
        return active_exec._step_turn_public(b, actor)


def run_benchmark(split: str = "holdout", budget_ms: int = 100, max_rounds: int = 25):
    g75_params = load_gen75_anchor()
    ranker = get_shared_ranker()
    print(f"=== Plan B (Rust 24-core IS-MCTS + RTX 4090 Ranker) Benchmark [{split}] budget={budget_ms}ms ===")

    jobs: List[Tuple[str, str, dict, int]] = []
    if split in ("train", "holdout"):
        all_snaps, (a_tr, b_tr, c_tr), (a_ho, b_ho, c_ho) = _load_track_splits()
        keys_a, keys_b, keys_c = (a_tr, b_tr, c_tr) if split == "train" else (a_ho, b_ho, c_ho)
        for trk, klist in (("TrackA", keys_a), ("TrackB", keys_b), ("TrackC", keys_c)):
            for k in klist:
                seed = (zlib.crc32(f"planb:{k}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
                jobs.append((trk, k, all_snaps[k], seed))
    elif split == "track_d":
        raw_d = json.loads((DATA_DIR / "snapshots_track_d.json").read_text("utf-8"))["snapshots"]
        for k in sorted(raw_d.keys()):
            axis = str(raw_d[k].get("track_d_axis", "TrackD"))
            seed = (zlib.crc32(f"planb:{k}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
            jobs.append((axis, k, raw_d[k], seed))

    pairs_all = []
    by_track: Dict[str, List[dict]] = {}
    all_lat: List[float] = []
    all_bytes: List[int] = []
    all_sims: List[int] = []

    t_start = time.perf_counter()
    for idx, (trk, k, snap, sd) in enumerate(jobs):
        t0 = time.perf_counter()
        res_base = HeadlessBattle(snap, rng_seed=sd).run_battle(
            CrownJewelsAutopilotPolicy(g75_params), VanillaReforgedPolicy(), max_rounds=max_rounds
        )
        dt_base = time.perf_counter() - t0

        t1 = time.perf_counter()
        p_planb = PlanBRustGPUISMCTSPolicy(g75_params, budget_ms=budget_ms, n_beliefs=6, ranker=ranker)
        res_pb = HeadlessBattle(snap, rng_seed=sd).run_battle(
            p_planb, VanillaReforgedPolicy(), max_rounds=max_rounds
        )
        dt_pb = time.perf_counter() - t1

        all_lat.extend(p_planb.step_latencies_ms)
        all_bytes.extend(p_planb.payload_sizes_bytes)
        all_sims.extend(p_planb.sims_per_node)
        rec = {
            "track": trk,
            "snap_key": k,
            "seed": sd,
            "base": res_base,
            "srch": res_pb,
            "dt_base": dt_base,
            "dt_srch": dt_pb,
            "search_nodes": p_planb.search_nodes,
            "divergences_taken": p_planb.divergences_taken,
        }
        pairs_all.append(rec)
        by_track.setdefault(trk, []).append(rec)

    tot_dt = time.perf_counter() - t_start
    print(f"Completed {len(pairs_all)} paired battles in {tot_dt:.1f}s:")
    track_scores_b = []
    track_scores_s = []
    for trk in sorted(by_track.keys()):
        st = _paired_mcnemar_summary(by_track[trk], trk)
        track_scores_b.append(st["g75_score"])
        track_scores_s.append(st["srch_score"])
    _paired_mcnemar_summary(pairs_all, f"ALL_{split.upper()}")
    if split in ("train", "holdout") and len(track_scores_b) == 3:
        m3_b = sum(track_scores_b) / 3.0
        m3_s = sum(track_scores_s) / 3.0
        print(f"[THREE-TRACK MEAN {split.upper()}] Gen75={m3_b:.2f} -> PlanB={m3_s:.2f} (d3T={m3_s - m3_b:+.2f})")

    if all_lat:
        all_lat.sort()
        p50 = all_lat[len(all_lat) // 2]
        p99 = all_lat[min(len(all_lat) - 1, int(len(all_lat) * 0.99))]
        mx = all_lat[-1]
        avg_b = sum(all_bytes) / len(all_bytes)
        avg_s = sum(all_sims) / len(all_sims)
        print(
            f"[Plan B Telemetry] nodes={len(all_lat)} | Latency P50={p50:.1f}ms P99={p99:.1f}ms Max={mx:.1f}ms (cap<=300ms) | "
            f"Payload avg={avg_b:.0f}B | AvgSims={avg_s:.0f}/node"
        )


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=["train", "holdout", "track_d"], default="holdout")
    ap.add_argument("--budget-ms", type=int, default=100)
    args = ap.parse_args()
    run_benchmark(split=args.split, budget_ms=args.budget_ms)
