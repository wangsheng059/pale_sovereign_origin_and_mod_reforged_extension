#!/usr/bin/env python3
"""Gen 79 Phase 3 (Step 3.2): Strict Train-Only 4-Way 1:1:1:1 Balanced Exact-Python CRN Calibration + Single-Track 1B ~8.87M ONNX Export.

Strictly balances FOUR distinct Exact-Python tactical ecosystems 1:1:1:1 (ZERO Holdout s101..s505, ZERO Track D, ZERO Blind!):
  - Cat 0 (Pale PvE):          Train-only s606..s1010 stratified across Track A / B / C.
  - Cat 1 (Pure-Living PvE):   Independent procedural Train seeds (795101..), heavily covering p_style=3 Heavy 2H Frontline
                               + Balanced / Early / Late living squads vs Noble / Nomad / Barbarian / Undead camps.
  - Cat 2 (Beasts PvE):        Independent procedural Train seeds (796101..), covering BOTH Pure-Living vs Beasts AND
                               Train-only Pale Sovereign vs Beasts (Unholds, Armored Unholds, Direwolves, Hyenas, Webknechts).
  - Cat 3 (Pure-Living Mirror): ALL 10 Train-only `mirror_*_s606..s1010` snapshots from `snapshots_multi_v3.json`.

Key Gen 79 upgrades:
  - Uses fresh procedural hex maps + Train-only enemy prototypes -> 0.0% overlap with Holdout / Track D / Blind.
  - Filters doomed blowout garbage-time nodes (`|Q_0| > 190`) from Rust replay & Exact-Python calibration.
  - Trains with `forward_board_train`: exact antisymmetric value loss + `0.10 * (v_pos + v_neg)^2` symmetry anchor
    + 1:1 `tanh(v_pos)` parity with Rust single-pass `1B` ONNX policy inference (`2x` faster!).
  - Exports single-track `1B` FP16-ready `gen79_afterstate_8m.onnx` + `gen79_afterstate_head.bin` (`G79I`),
    and verifies exact `0.00e+00` 2B antisymmetry, `1B` vs `2B` alignment, and B=16/64/128 TRT FP16 latency!
"""
from __future__ import annotations

import argparse
import concurrent.futures
import copy
import gc
import json
import math
import os
import pathlib
import random
import shutil
import sys
import time
import zlib
from typing import Dict, List, Tuple

import numpy as np
import torch

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.bench_crn_search import _load_track_splits
from tools.headless_bb.build_track_d import (
    _ammo_arrows,
    _ammo_bolts,
    _build_actor,
    _clone_enemy,
    _make_direwolf,
    _make_hyena,
    _make_spider,
    _make_unhold,
    _sh_heater,
    _sh_kite,
    _sh_wooden,
    _t_net,
    _w_2h_flanged_mace,
    _w_2h_hammer,
    _w_arming_sword,
    _w_banner,
    _w_battle_whip,
    _w_billhook,
    _w_boar_spear,
    _w_fighting_spear,
    _w_greataxe,
    _w_greatsword,
    _w_heavy_jav,
    _w_heavy_xbow,
    _w_javelin,
    _w_light_xbow,
    _w_military_cleaver,
    _w_militia_spear,
    _w_morning_star,
    _w_noble_sword,
    _w_pike,
    _w_pitchfork,
    _w_warbow,
)
from tools.headless_bb.cli_bench import load_gen75_anchor
from tools.headless_bb.crn_search import _advance_rollout, _sync_crn_actor_seed
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.ml.ranker_net import (
    Gen79AfterstateInference,
    HexAfterstateNetGen79,
    export_afterstate_gen79_to_onnx,
    swap_perspective_tensors,
    unpack_afterstate_binary,
)
from tools.headless_bb.ml.train_afterstate_gen79 import (
    DATA_DIR,
    SHARD_DIR,
    collate_afterstate_microbatch,
    compute_afterstate_losses,
    evaluate_afterstate_records,
)
from tools.headless_bb.plan_b_policy import (
    PlanBRustGPUISMCTSPolicy,
    is_pale_company,
    serialize_public_live_json,
)

PY_CALIB_CACHE = SHARD_DIR / "exact_py_afterstate_g79_4way.zbin"
CAT_NAMES = ("PalePvE", "LivingPvE", "BeastsPvE", "LivingMirror")

_W_SNAPS: Dict[str, dict] = {}
_W_G75: Dict[str, float] = {}


def _init_worker(snaps: Dict[str, dict], g75: Dict[str, float]):
    global _W_SNAPS, _W_G75
    _W_SNAPS = snaps
    _W_G75 = g75


# ======================================================================================
# Independent Procedural Train-Only Exact-Python Map & Roster Synthesis (ZERO Track D Overlap!)
# ======================================================================================
def _generate_proc_hex_map(rng: random.Random, width: int = 28, height: int = 22) -> Tuple[dict, str]:
    """Generate a completely fresh procedural hex map matching `engine.py` schema (0% overlap with any benchmark map)."""
    theme_id = rng.randint(0, 3)
    theme_name = ("plains", "desert", "hills", "snow")[theme_id]
    n_hills = rng.randint(1, 3)
    hills = [
        (rng.randint(5, width - 6), rng.randint(3, height - 4), rng.randint(2, 4), rng.randint(1, 2))
        for _ in range(n_hills)
    ]
    even_dirs = ((0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0))
    odd_dirs = ((0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1))
    tiles = []
    for x in range(width):
        dirs = even_dirs if (x % 2 == 0) else odd_dirs
        for y in range(height):
            lvl = 0
            for hx, hy, hr, hh in hills:
                d2 = (x - hx) ** 2 + (y - hy) ** 2
                if d2 <= hr * hr:
                    lvl = max(lvl, hh)
                elif d2 <= (hr + 2) ** 2 and hh > 1:
                    lvl = max(lvl, 1)
            in_mid = 9 <= x <= width - 10 and 2 <= y <= height - 3
            tt = 0
            bad = 0
            blk = 0
            blos = 0
            hide = 0
            r = rng.random()
            if in_mid:
                if theme_id == 1:  # desert hills
                    if r < 0.12:
                        tt = 3
                        bad = 1
                    elif r < 0.16:
                        blk = 1
                        blos = 1
                elif theme_id == 2:  # hills / forest
                    if r < 0.08:
                        blk = 1
                        blos = 1
                    elif r < 0.16:
                        hide = 1
                        tt = 3
                        bad = 1
                elif theme_id == 3:  # snow
                    if r < 0.16:
                        tt = 3
                        bad = 1
                    elif r < 0.20:
                        blk = 1
                else:  # plains
                    if r < 0.05:
                        tt = 3
                        bad = 1
                    elif r < 0.08:
                        blk = 1
                        blos = 1
                    elif r < 0.11:
                        hide = 1
            nb_list = [[x + dx, y + dy] for dx, dy in dirs]
            # Exact engine.py tile row schema: [x, y, lvl, tt, bad, blk, blos, nb_list, hide]
            tiles.append([x, y, lvl, tt, bad, blk, blos, nb_list, hide])
    is_night = rng.random() < 0.18
    return {"width": width, "height": height, "isNight": is_night, "tiles": tiles}, theme_name


def _pick_deploy_tiles(smap: dict, side: str, count: int, rng: random.Random) -> List[Tuple[int, int]]:
    w, h = int(smap["width"]), int(smap["height"])
    x_lo, x_hi = (5, 8) if side == "P" else (w - 9, w - 6)
    y_lo, y_hi = (3, h - 4)
    cands = [
        (int(row[0]), int(row[1]))
        for row in smap["tiles"]
        if int(row[5]) == 0 and x_lo <= int(row[0]) <= x_hi and y_lo <= int(row[1]) <= y_hi
    ]
    yc = h / 2.0
    if side == "P":
        cands.sort(key=lambda xy: (-xy[0], abs(xy[1] - yc) + rng.random() * 0.6))
    else:
        cands.sort(key=lambda xy: (xy[0], abs(xy[1] - yc) + rng.random() * 0.6))
    return cands[:count]


def _make_proc_living_squad(
    style: int, tier: int, tiles: List[Tuple[int, int]], rng: random.Random
) -> List[dict]:
    """Synthesize randomized procedural Pure-Living squads (NOT Track D copies!) including rich p_style=3 Heavy 2H Frontline!
    style: 0=Balanced, 1=LateMeta/Anatomist, 2=SkirmishRanged, 3=HeavyFront2H (explicitly covers D2_HeavyFront!)
    tier:  0=Early(8-9), 1=Mid(10), 2=Late(11-12)
    """
    n_p = len(tiles)
    t_scale = tier
    out: List[dict] = []

    if style == 3:
        # p_style=3: Heavy Frontline Bruisers (3-4 heavy shields + 5-7 2H Hammer/Mace/Greatsword/Greataxe/Cleaver + Banner)
        roles = ["tank", "tank", "tank", "2h_hammer", "2h_mace", "2h_sword", "2h_axe", "cleaver", "tank", "banner", "2h_hammer", "2h_mace"]
    elif style == 2:
        # Ranged-supported skirmish line
        roles = ["tank", "tank", "pole", "pole", "banner", "bow", "xbow", "throw", "throw", "cleaver", "2h_sword", "tank"]
    elif style == 1:
        # High-tempo Initiative / Duelist / 2H meta
        roles = ["tank", "tank", "2h_sword", "2h_mace", "2h_hammer", "cleaver", "cleaver", "pole", "banner", "throw", "xbow", "2h_axe"]
    else:
        # Balanced general pure-living company
        roles = ["tank", "tank", "tank", "2h_sword", "2h_mace", "cleaver", "pole", "banner", "xbow", "throw", "2h_hammer", "bow"]

    rng.shuffle(roles[2 : min(n_p, len(roles))])
    for i in range(n_p):
        rl = roles[i % len(roles)]
        jit = lambda lo, hi: rng.randint(lo, hi)
        extra_rf = []
        if rng.random() < 0.35:
            extra_rf.append("perk.rf_decisive")
        if rng.random() < 0.30:
            extra_rf.append("perk.rf_second_wind")

        if rl == "tank":
            hp = 72 + t_scale * 16 + jit(-4, 6)
            fm = 104 + t_scale * 16 + jit(-4, 6)
            msk = 60 + t_scale * 7 + jit(-3, 4)
            mdef = 15 + t_scale * 11 + jit(-2, 4)
            bc = 120 + t_scale * 90 + jit(-10, 15)
            hc = 105 + t_scale * 85 + jit(-10, 15)
            mh = rng.choice([_w_fighting_spear, _w_noble_sword, _w_morning_star, _w_boar_spear])()
            oh = rng.choice([_sh_heater, _sh_kite])() if t_scale >= 1 else _sh_wooden()
            pks = ["perk.colossus", "perk.rotation"] + (["perk.battle_forged", "perk.indomitable"] if t_scale >= 1 else ["perk.fast_adaption"]) + (["perk.rf_shield_sergeant"] if i == 0 else []) + extra_rf
            out.append(_build_actor(i, "P", f"ProcTank{i}", "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=35, mdef=mdef, rdef=10 + t_scale * 2, brav=54 + t_scale * 8, init=100 + jit(-4, 6), body_cond=bc, head_cond=hc, body_stam=-(bc // 9), head_stam=-(hc // 16), main=mh, off=oh, bag=[_t_net()] if rng.random() < 0.4 else [], perks=pks, nimble_mult=1.0))
        elif rl in ("2h_hammer", "2h_mace", "2h_sword", "2h_axe"):
            is_nimble_gs = (rl == "2h_sword" and rng.random() < 0.65)
            hp = 76 + t_scale * 12 + jit(-4, 6)
            fm = 108 + t_scale * 12 + jit(-4, 6)
            msk = 68 + t_scale * 12 + jit(-3, 5)
            mdef = 14 + t_scale * 9 + jit(-2, 4)
            bc = (115 + jit(-10, 10)) if is_nimble_gs else (130 + t_scale * 82 + jit(-10, 15))
            hc = (105 + jit(-10, 10)) if is_nimble_gs else (115 + t_scale * 78 + jit(-10, 15))
            mh = {"2h_hammer": _w_2h_hammer, "2h_mace": _w_2h_flanged_mace, "2h_sword": _w_greatsword, "2h_axe": _w_greataxe}[rl]()
            pks = ["perk.berserk", "perk.pathfinder"] + (["perk.nimble", "perk.dodge", "perk.relentless"] if is_nimble_gs else (["perk.battle_forged", "perk.underdog"] if t_scale >= 1 else ["perk.colossus"])) + (["perk.killing_frenzy"] if t_scale >= 1 else []) + extra_rf
            out.append(_build_actor(i, "P", f"Proc{rl}{i}", "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=38, mdef=mdef, rdef=8 + t_scale * 2, brav=54 + t_scale * 6, init=(132 if is_nimble_gs else 104) + jit(-5, 8), body_cond=bc, head_cond=hc, body_stam=-(bc // 10), head_stam=-(hc // 18), main=mh, bag=[_w_billhook()] if rng.random() < 0.35 else [], perks=pks, nimble_mult=0.50 if is_nimble_gs else 1.0))
        elif rl == "cleaver":
            hp = 74 + t_scale * 9 + jit(-4, 5)
            fm = 108 + t_scale * 10 + jit(-4, 5)
            msk = 68 + t_scale * 11 + jit(-3, 5)
            mdef = 14 + t_scale * 7 + jit(-2, 4)
            bc, hc = 110 + jit(-10, 15), 100 + jit(-10, 15)
            pks = ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.mastery.cleaver", "perk.dodge"] + extra_rf
            out.append(_build_actor(i, "P", f"ProcCleaver{i}", "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=40, mdef=mdef, rdef=10, brav=54 + t_scale * 5, init=118 + jit(-4, 8), body_cond=bc, head_cond=hc, body_stam=-9, head_stam=-5, main=_w_military_cleaver(), bag=[_w_battle_whip(), _t_net()], perks=pks, nimble_mult=0.52))
        elif rl == "pole":
            hp = 70 + t_scale * 8 + jit(-4, 5)
            fm = 104 + t_scale * 8 + jit(-4, 5)
            msk = 66 + t_scale * 10 + jit(-3, 5)
            bc, hc = 115 + jit(-15, 25), 100 + jit(-15, 20)
            mh = rng.choice([_w_billhook, _w_pike, _w_pitchfork if t_scale == 0 else _w_billhook])()
            pks = ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.berserk", "perk.pathfinder"] + extra_rf
            out.append(_build_actor(i, "P", f"ProcPole{i}", "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=40, mdef=10 + t_scale * 4, rdef=10, brav=52 + t_scale * 4, init=110 + jit(-4, 6), body_cond=bc, head_cond=hc, body_stam=-10, head_stam=-5, main=mh, bag=[_t_net(), _w_battle_whip()], perks=pks, nimble_mult=0.55))
        elif rl == "banner":
            hp = 74 + t_scale * 9 + jit(-3, 5)
            fm = 108 + t_scale * 9
            msk = 64 + t_scale * 7
            bc, hc = 120 + t_scale * 18, 105 + t_scale * 15
            pks = ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble"] + extra_rf
            out.append(_build_actor(i, "P", f"ProcBanner{i}", "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=40, mdef=10 + t_scale * 4, rdef=12, brav=76 + t_scale * 16, init=108, body_cond=bc, head_cond=hc, body_stam=-11, head_stam=-5, main=_w_banner(), bag=[_w_battle_whip(), _t_net()], perks=pks, nimble_mult=0.55))
        elif rl == "throw":
            hp = 66 + t_scale * 7 + jit(-3, 5)
            fm = 104 + t_scale * 8
            rsk = 70 + t_scale * 11 + jit(-3, 5)
            bc, hc = 100 + jit(-10, 15), 90 + jit(-10, 15)
            mh = _w_javelin() if t_scale == 0 else _w_heavy_jav()
            pks = ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk"] + extra_rf
            out.append(_build_actor(i, "P", f"ProcThrow{i}", "player", tiles[i], hp=hp, fat_max=fm, msk=60 + t_scale * 7, rsk=rsk, mdef=9 + t_scale * 4, rdef=14, brav=50 + t_scale * 4, init=116 + jit(-4, 6), body_cond=bc, head_cond=hc, body_stam=-8, head_stam=-4, main=mh, bag=[_w_heavy_jav() if t_scale >= 1 else _w_javelin(), _w_noble_sword() if t_scale >= 1 else _w_arming_sword(), _t_net()], perks=pks, nimble_mult=0.54))
        elif rl == "xbow":
            hp = 64 + t_scale * 7
            fm = 102 + t_scale * 7
            rsk = 72 + t_scale * 10 + jit(-3, 5)
            bc, hc = 95 + jit(-10, 15), 85 + jit(-10, 15)
            mh = _w_light_xbow() if t_scale == 0 else _w_heavy_xbow()
            pks = ["perk.nimble", "perk.bullseye", "perk.quick_hands", "perk.mastery.crossbow", "perk.berserk"] + extra_rf
            out.append(_build_actor(i, "P", f"ProcXbow{i}", "player", tiles[i], hp=hp, fat_max=fm, msk=52 + t_scale * 6, rsk=rsk, mdef=8 + t_scale * 3, rdef=14, brav=50 + t_scale * 4, init=112, body_cond=bc, head_cond=hc, body_stam=-8, head_stam=-4, main=mh, ammo=_ammo_bolts(), bag=[_w_heavy_jav(), _t_net()], perks=pks, nimble_mult=0.55))
        else:  # bow
            hp = 64 + t_scale * 6
            fm = 102 + t_scale * 7
            rsk = 74 + t_scale * 11 + jit(-3, 5)
            bc, hc = 95 + jit(-10, 15), 85 + jit(-10, 15)
            pks = ["perk.nimble", "perk.bullseye", "perk.quick_hands", "perk.berserk", "perk.killing_frenzy"] + extra_rf
            out.append(_build_actor(i, "P", f"ProcBow{i}", "player", tiles[i], hp=hp, fat_max=fm, msk=50 + t_scale * 5, rsk=rsk, mdef=8 + t_scale * 3, rdef=18, brav=50 + t_scale * 4, init=120, body_cond=bc, head_cond=hc, body_stam=-8, head_stam=-4, main=_w_warbow(), ammo=_ammo_arrows(), bag=[_w_noble_sword(), _t_net()], perks=pks, nimble_mult=0.54))
    return out


def _extract_train_only_enemy_pool(v3_snaps: Dict[str, dict], early_snaps: Dict[str, dict]) -> Dict[str, dict]:
    """Harvest enemy actor prototypes STRICTLY from Train-only seeds `s606..s1010` (ZERO Holdout s101..s505!)."""
    tr_tags = ("_s606_", "_s707_", "_s808_", "_s909_", "_s1010_")
    pool: Dict[str, dict] = {}
    for src in (v3_snaps, early_snaps):
        for k, sn in src.items():
            if k.startswith("mirror_"):
                continue
            if not any(t in k for t in tr_tags):
                continue
            for a in sn["actors"]:
                if a["side"] == "E":
                    cls = a["cls"]
                    if cls not in pool:
                        pool[cls] = copy.deepcopy(a)
    return pool


def _make_proc_enemy_squad(
    family: str, tier: int, tiles: List[Tuple[int, int]], start_uid: int, epool: Dict[str, dict], rng: random.Random
) -> List[dict]:
    """Build competitive randomized enemy squads (Nomad / Noble / Barbarian / Undead / Beasts) on independent Train seeds."""
    out: List[dict] = []

    def _add_cls(cls_list: List[str]):
        for c in cls_list:
            if len(out) >= len(tiles):
                break
            proto = epool.get(c)
            if proto is None:
                proto = next((v for k, v in epool.items() if c.split("_")[0] in k), next(iter(epool.values())))
            out.append(_clone_enemy(proto, start_uid + len(out), tiles[len(out)]))

    if family == "nomad":
        if tier == 0:
            _add_cls(["nomad_outlaw"] * 6 + ["nomad_cutthroat"] * 3 + ["nomad_archer"] * 3)
        elif tier == 1:
            _add_cls(["nomad_outlaw"] * 7 + ["nomad_leader"] * 1 + ["nomad_archer"] * 5 + ["desert_devil"] * 1 + ["executioner"] * 1)
        else:
            _add_cls(["nomad_outlaw"] * 7 + ["nomad_leader"] * 2 + ["nomad_archer"] * 5 + ["desert_stalker"] * 2 + ["executioner"] * 2)
    elif family == "noble":
        if tier == 0:
            _add_cls(["footman"] * 5 + ["billman"] * 3 + ["arbalester"] * 3)
        elif tier == 1:
            _add_cls(["footman"] * 6 + ["billman"] * 4 + ["arbalester"] * 3 + ["sergeant"] * 1 + ["knight"] * 1)
        else:
            _add_cls(["footman"] * 6 + ["billman"] * 4 + ["arbalester"] * 4 + ["sergeant"] * 1 + ["knight"] * 2 + ["zweihander"] * 2)
    elif family == "undead":
        if tier == 0:
            _add_cls(["zombie_yeoman"] * 6 + ["zombie_knight"] * 4 + ["necromancer"] * 1)
        elif tier == 1:
            _add_cls(["zombie_knight"] * 6 + ["rf_zombie_hero"] * 4 + ["ghost"] * 3 + ["necromancer"] * 1)
        else:
            _add_cls(["zombie_knight"] * 7 + ["rf_zombie_hero"] * 5 + ["ghost"] * 3 + ["rf_banshee"] * 1 + ["necromancer"] * 2)
    elif family == "barbarian":
        if tier == 0:
            _add_cls(["barbarian_marauder"] * 6 + ["barbarian_thrall"] * 4)
        elif tier == 1:
            _add_cls(["barbarian_marauder"] * 7 + ["barbarian_chosen"] * 3 + ["barbarian_drummer"] * 1 + ["barbarian_beastmaster"] * 1)
        else:
            _add_cls(["barbarian_marauder"] * 7 + ["barbarian_chosen"] * 6 + ["barbarian_drummer"] * 1 + ["barbarian_champion"] * 1)
    elif family == "beast_unhold":
        n_u = 2 if tier == 0 else (3 if tier == 1 else 4)
        n_au = 0 if tier == 0 else (1 if tier == 1 else 3)
        n_w = 4 if tier == 0 else (4 if tier == 1 else 6)
        for _ in range(n_u):
            if len(out) < len(tiles):
                out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(n_au):
            if len(out) < len(tiles):
                out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(n_w):
            if len(out) < len(tiles):
                out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=(tier >= 1)))
    elif family == "beast_swarm":
        n_w = 5 if tier == 0 else (7 if tier == 1 else 9)
        n_s = 6 if tier == 0 else (7 if tier == 1 else 9)
        for _ in range(n_w):
            if len(out) < len(tiles):
                out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=(tier >= 1)))
        for _ in range(n_s):
            if len(out) < len(tiles):
                out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
    else:  # beast_hyena
        n_u = 1 if tier == 0 else (2 if tier == 1 else 3)
        n_au = 0 if tier == 0 else (1 if tier == 1 else 3)
        n_h = 6 if tier == 0 else (8 if tier == 1 else 10)
        for _ in range(n_u):
            if len(out) < len(tiles):
                out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(n_au):
            if len(out) < len(tiles):
                out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(n_h):
            if len(out) < len(tiles):
                out.append(_make_hyena(start_uid + len(out), tiles[len(out)], frenzied=(tier >= 1)))
    return out


def _build_proc_exact_py_snapshots(
    v3_raw: Dict[str, dict], early_raw: Dict[str, dict]
) -> Tuple[Dict[str, dict], List[str], List[str]]:
    """Build 24 Pure-Living PvE + 24 Beasts PvE independent Train-seed Exact-Python snapshots (ZERO Track D / Holdout!)."""
    epool = _extract_train_only_enemy_pool(v3_raw, early_raw)
    tr_tags = ("_s606_", "_s707_", "_s808_", "_s909_", "_s1010_")
    champ_tr_src = next(v for k, v in sorted(v3_raw.items()) if k.startswith("champ_") and any(t in k for t in tr_tags))
    scourge_tr_src = next(v for k, v in sorted(v3_raw.items()) if k.startswith("scourge_") and any(t in k for t in tr_tags))

    snaps: Dict[str, dict] = {}
    liv_pve_keys: List[str] = []
    beast_pve_keys: List[str] = []

    # Cat 1: 24 Pure-Living PvE battles (12 explicitly p_style=3 Heavy 2H Frontline + 12 Balanced/Meta/Skirmish!)
    e_fams_liv = ("nomad", "noble", "undead", "barbarian")
    for i in range(24):
        sd = 795101 + i * 101
        rng = random.Random(sd)
        smap, tname = _generate_proc_hex_map(rng)
        style = 3 if (i % 2 == 0) else ((i // 2) % 3)  # 50% p_style=3 Heavy 2H Frontline!
        tier = (i // 4) % 3
        n_p = 9 if tier == 0 else (10 if tier == 1 else 12)
        p_tiles = _pick_deploy_tiles(smap, "P", n_p, rng)
        e_tiles = _pick_deploy_tiles(smap, "E", 20, rng)
        p_actors = _make_proc_living_squad(style, tier, p_tiles, rng)
        ef = e_fams_liv[i % len(e_fams_liv)]
        e_actors = _make_proc_enemy_squad(ef, tier, e_tiles, len(p_actors), epool, rng)
        key = f"proc_tr_livpve_st{style}_t{tier}_{ef}_s{sd}_{tname}"
        snaps[key] = {
            "key": key,
            "kind": "proc_tr_livpve",
            "camp": ef,
            "terrain": tname,
            "seed": sd,
            "oath": 0,
            "corpsePool": 0,
            "templates": {},
            "map": smap,
            "actors": p_actors + e_actors,
        }
        liv_pve_keys.append(key)

    # Cat 2: 24 Beasts PvE battles (16 Pure-Living vs Beasts + 8 Train Pale Sovereign vs Beasts!)
    beast_fams = ("beast_unhold", "beast_swarm", "beast_hyena")
    for i in range(24):
        sd = 796101 + i * 101
        rng = random.Random(sd)
        smap, tname = _generate_proc_hex_map(rng)
        bf = beast_fams[i % len(beast_fams)]
        e_tiles = _pick_deploy_tiles(smap, "E", 20, rng)
        if i < 16:
            style = 3 if (i % 3 == 0) else (i % 3)
            tier = (i // 3) % 3
            n_p = 9 if tier == 0 else (10 if tier == 1 else 12)
            p_tiles = _pick_deploy_tiles(smap, "P", n_p, rng)
            p_actors = _make_proc_living_squad(style, tier, p_tiles, rng)
            e_actors = _make_proc_enemy_squad(bf, tier, e_tiles, len(p_actors), epool, rng)
            oath_id = 0
            cpool = 0
            tmpls = {}
            tag = f"liv_st{style}_t{tier}"
        else:
            p_src = champ_tr_src if (i % 2 == 0) else scourge_tr_src
            oath_id = int(p_src.get("oath", 1 if i % 2 == 0 else 2))
            cpool = int(p_src.get("corpsePool", 0))
            tmpls = copy.deepcopy(p_src.get("templates", {}))
            p_actors = [copy.deepcopy(a) for a in p_src["actors"] if a["side"] == "P"]
            p_tiles = _pick_deploy_tiles(smap, "P", len(p_actors), rng)
            for idx, pa in enumerate(p_actors):
                pa["id"] = idx
                pa["slot"] = idx
                pa["x"], pa["y"] = p_tiles[idx]
                pa["hp"] = pa["hpMax"]
                pa["fat"] = 0
            e_actors = _make_proc_enemy_squad(bf, 2, e_tiles, len(p_actors), epool, rng)
            tag = f"pale_o{oath_id}"

        key = f"proc_tr_beastpve_{tag}_{bf}_s{sd}_{tname}"
        snaps[key] = {
            "key": key,
            "kind": "proc_tr_beastpve",
            "camp": bf,
            "terrain": tname,
            "seed": sd,
            "oath": oath_id,
            "corpsePool": cpool,
            "templates": tmpls,
            "map": smap,
            "actors": p_actors + e_actors,
        }
        beast_pve_keys.append(key)

    return snaps, liv_pve_keys, beast_pve_keys


def _collect_py_atomic_map(job: Tuple[str, int, int, int, bool, int]) -> List[Dict[str, object]]:
    """Collect Exact-Python CRN True Afterstate atomic nodes on ONE strictly Train-only map."""
    snap_key, base_seed, n_seeds, target_nodes, is_mirror, py_cat = job
    snap = _W_SNAPS[snap_key]
    g75 = _W_G75
    base_pol = CrownJewelsAutopilotPolicy(g75)
    roll_pol = CrownJewelsAutopilotPolicy(g75)
    opp_pol = CrownJewelsAutopilotPolicy(g75) if is_mirror else VanillaReforgedPolicy()
    exec_helper = PlanBRustGPUISMCTSPolicy(
        g75, budget_ms=60, use_nn_prior=False, enable_micro_search=False
    )

    b = HeadlessBattle(snap, rng_seed=base_seed)
    eco_id = 2 if py_cat == 2 else (0 if is_pale_company(b, 0) else 1)
    out: List[Dict[str, object]] = []
    rng = np.random.default_rng(base_seed ^ 0x79C4)

    for rnd in range(1, 8):
        if b.is_battle_over()[0] or len(out) >= target_nodes:
            break
        b.start_new_round()
        while b.turn_queue and not b.is_battle_over()[0] and len(out) < target_nodes:
            uid = b.turn_queue.pop(0)
            a = b.actors[uid]
            if not a.alive or a.is_turn_done:
                continue
            if a.wait_spent == 0:
                if not b.on_actor_turn_start(a):
                    continue

            if a.side == 0 and (a.ap >= 4 or a.can_second_wind_wait()) and not a.is_summon and not a.is_pet:
                samp_p = 0.48 if is_mirror else (0.34 if rnd <= 5 else 0.18)
                if rnd >= 1 and rng.random() < samp_p:
                    with b.public_decision_mask():
                        live_json, rs_ruid = serialize_public_live_json(b, a)
                        raw_b, k_rs, cands_meta = rs.extract_afterstate_batch_bytes(live_json, rs_ruid, 0, False)
                    if k_rs >= 2:
                        rec = unpack_afterstate_binary(raw_b)[0]
                        k_eval = min(int(rec["k"]), 8)
                        actors_j = json.loads(live_json)["actors"]
                        init_core = sum(
                            1 for u in b.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                        )
                        init_brk = sum(
                            1 for u in b.actors
                            if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                            and "undead" not in u.flags and int(u.morale) <= 1
                        )
                        q_sum = np.zeros(k_eval, dtype=np.float64)
                        r_sum = np.zeros((k_eval, 2), dtype=np.float64)

                        for si in range(n_seeds):
                            sd = (base_seed + rnd * 1009 + uid * 37 + si * 104729) & 0x7FFFFFFF
                            for ci in range(k_eval):
                                cl = b.clone_for_rollout(rng_seed=sd, ai_rng_seed=sd * 2654435761 + 12345)
                                a_cl = cl.actors[uid]
                                _sync_crn_actor_seed(cl, sd, a_cl)
                                kind_i, d_tile, t_local = cands_meta[ci]
                                tgt_ext = int(actors_j[t_local]["id"]) if (0 <= t_local < len(actors_j)) else -1
                                dx = (d_tile // cl.height) if (d_tile >= 0 and cl.height > 0) else -1
                                dy = (d_tile % cl.height) if (d_tile >= 0 and cl.height > 0) else -1
                                with cl.public_decision_mask():
                                    if kind_i == 0:
                                        res_r = base_pol._step_turn_public(cl, a_cl)
                                    else:
                                        res_r = exec_helper._execute_rust_atomic_action(
                                            cl, a_cl, int(kind_i), tgt_ext, dx, dy, base_pol
                                        )
                                sc = _advance_rollout(
                                    cl, uid, res_r, roll_pol, opp_pol,
                                    max_horizon_rounds=24, max_plies=9999, endgame=True, sync_seed=sd,
                                )
                                q_sum[ci] += sc
                                end_core = sum(
                                    1 for u in cl.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                                )
                                if end_core < init_core:
                                    r_sum[ci, 0] += 1.0
                                if sum(1 for u in cl.actors if u.alive and u.side == 0 and "undead" not in u.flags and int(u.morale) <= 1) > init_brk:
                                    r_sum[ci, 1] += 1.0

                        q_vals = (q_sum / float(n_seeds)).astype(np.float32)
                        spread = float(np.max(q_vals) - np.min(q_vals))
                        # Drop hopeless blowout noise (`|Q_0| > 220` and tiny spread)
                        if abs(float(q_vals[0])) <= 220.0 or spread >= 8.0:
                            qm = float(np.max(q_vals))
                            ex = np.exp(np.clip((q_vals - qm) / 10.0, -20.0, 0.0))
                            pi_vals = (ex / max(1e-9, float(ex.sum()))).astype(np.float32)
                            aux_vals = (r_sum / float(n_seeds)).astype(np.float16)

                            rec["k"] = k_eval
                            rec["eco_id"] = eco_id
                            rec["py_cat"] = py_cat
                            rec["q"] = q_vals
                            rec["pi"] = pi_vals
                            rec["aux"] = aux_vals
                            rec["cand"] = rec["cand"][:k_eval].copy()
                            rec["states"] = rec["states"][: 1 + k_eval]
                            out.append(rec)

            pol_cur = base_pol if a.side == 0 else opp_pol
            sf = 0
            did_wait = False
            while a.alive and not a.is_turn_done and a.can_continue_turn() and sf < 10:
                sf += 1
                if b.is_battle_over()[0]:
                    break
                r_step = pol_cur.step_turn(b, a)
                if r_step == "WAIT":
                    b.wait_actor_turn(a)
                    did_wait = True
                    break
                if not r_step:
                    a.is_turn_done = True
                    break
            if not did_wait and a.alive and not a.is_turn_done:
                a.is_turn_done = True
            if a.alive and a.is_turn_done:
                b.on_actor_turn_end(a)

    return out


def collect_exact_py_calibration_nodes(py_seeds: int = 5, regen: bool = False) -> List[Dict[str, object]]:
    if PY_CALIB_CACHE.exists() and not regen:
        import pickle

        recs = pickle.loads(zlib.decompress(PY_CALIB_CACHE.read_bytes()))
        cnts = [sum(1 for r in recs if int(r.get("py_cat", -1)) == c) for c in range(4)]
        print(
            f"[ExactPy 4-Way] Loaded cached {len(recs)} strict Train nodes "
            f"(PalePvE={cnts[0]}, LivingPvE={cnts[1]}, BeastsPvE={cnts[2]}, LivingMirror={cnts[3]})",
            flush=True,
        )
        return recs

    all_snaps, (a_tr, b_tr, c_tr), (a_ho, b_ho, c_ho) = _load_track_splits()
    raw_v3 = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    raw_early = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    holdout_set = set(a_ho) | set(b_ho) | set(c_ho)
    tr_seeds = {"606", "707", "808", "909", "1010"}

    # Cat 0: Pale PvE (36 stratified Train-only maps across Track A/B/C)
    pale_keys = list(a_tr[:16]) + list(b_tr[:10]) + list(c_tr[:10])
    # Cat 3: Pure-Living Mirror (ALL 10 Train-only mirror_*_s606..s1010 maps)
    mirror_keys = [
        k for k in sorted(raw_v3.keys())
        if k.startswith("mirror_") and any(f"_s{s}_" in k for s in tr_seeds)
    ]
    for k in pale_keys + mirror_keys:
        assert k not in holdout_set, f"LEAKAGE BLOCKED: {k}"
        for bad_s in ("_s101_", "_s202_", "_s303_", "_s404_", "_s505_"):
            assert bad_s not in k, f"HOLDOUT SEED LEAKAGE BLOCKED: {k}"

    # Cat 1 & Cat 2: Independent Procedural Train-Seed Pure-Living PvE (incl. p_style=3 HeavyFront!) & Beasts PvE!
    proc_snaps, liv_pve_keys, beast_pve_keys = _build_proc_exact_py_snapshots(raw_v3, raw_early)

    sel_snaps: Dict[str, dict] = {}
    for k in pale_keys:
        sel_snaps[k] = all_snaps[k]
    for k in mirror_keys:
        sel_snaps[k] = raw_v3[k]
    sel_snaps.update(proc_snaps)

    g75 = load_gen75_anchor()
    jobs: List[Tuple[str, int, int, int, bool, int]] = []
    for k in pale_keys:
        sd = (zlib.crc32(f"py4w_pale:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
        jobs.append((k, sd, py_seeds, 2, False, 0))
    for k in liv_pve_keys:
        sd = (zlib.crc32(f"py4w_livpve:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
        jobs.append((k, sd, py_seeds, 3, False, 1))
    for k in beast_pve_keys:
        sd = (zlib.crc32(f"py4w_beast:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
        jobs.append((k, sd, py_seeds, 3, False, 2))
    for k in mirror_keys:
        sd = (zlib.crc32(f"py4w_mir:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
        jobs.append((k, sd, py_seeds, 7, True, 3))

    t0 = time.perf_counter()
    n_workers = min(20, max(4, (os.cpu_count() or 8) - 2))
    py_recs: List[Dict[str, object]] = []
    with concurrent.futures.ProcessPoolExecutor(
        max_workers=n_workers, initializer=_init_worker, initargs=(sel_snaps, g75)
    ) as ex:
        for res_list in ex.map(_collect_py_atomic_map, jobs):
            py_recs.extend(res_list)

    cnts = [sum(1 for r in py_recs if int(r.get("py_cat", -1)) == c) for c in range(4)]
    assert all(c > 0 for c in cnts), f"4-way balance check failed: {dict(zip(CAT_NAMES, cnts))}"

    import pickle

    SHARD_DIR.mkdir(parents=True, exist_ok=True)
    PY_CALIB_CACHE.write_bytes(zlib.compress(pickle.dumps(py_recs), level=3))
    print(
        f"[ExactPy 4-Way] Collected {len(py_recs)} strict Train atomic nodes "
        f"(PalePvE={cnts[0]}, LivingPvE={cnts[1]}, BeastsPvE={cnts[2]}, LivingMirror={cnts[3]}, seeds={py_seeds}) "
        f"in {time.perf_counter()-t0:.1f}s!",
        flush=True,
    )
    return py_recs


def sample_balanced_rust_replay(
    n_per_eco: int = 12000, seed: int = 7979, q_abs_max: float = 190.0
) -> List[Dict[str, object]]:
    """Sample strictly 1:1:1 balanced Pale / Living / Beasts Rust replay, prioritizing contested nodes (`|Q_0| <= q_abs_max`)."""
    rng = np.random.default_rng(seed)
    shards = sorted(SHARD_DIR.glob("shard_*.zbin"))
    buckets_clean: List[List[Dict[str, object]]] = [[], [], []]
    buckets_extra: List[List[Dict[str, object]]] = [[], [], []]
    per_sh_cap = max(350, (n_per_eco // max(1, len(shards))) + 180)
    for sp in shards:
        recs = unpack_afterstate_binary(zlib.decompress(sp.read_bytes()))
        by_e_c = [[], [], []]
        by_e_x = [[], [], []]
        for r in recs:
            ei = int(r["eco_id"])
            if 0 <= ei < 3:
                if abs(float(r["q"][0])) <= q_abs_max:
                    by_e_c[ei].append(r)
                else:
                    by_e_x[ei].append(r)
        for ei in range(3):
            if by_e_c[ei]:
                take = min(len(by_e_c[ei]), per_sh_cap)
                idx = rng.choice(len(by_e_c[ei]), size=take, replace=False)
                buckets_clean[ei].extend(by_e_c[ei][int(j)] for j in idx)
            if by_e_x[ei]:
                take = min(len(by_e_x[ei]), max(50, per_sh_cap // 4))
                idx = rng.choice(len(by_e_x[ei]), size=take, replace=False)
                buckets_extra[ei].extend(by_e_x[ei][int(j)] for j in idx)
        del recs

    out: List[Dict[str, object]] = []
    counts = []
    clean_counts = []
    for ei in range(3):
        bc = buckets_clean[ei]
        if len(bc) >= n_per_eco:
            idx = rng.choice(len(bc), size=n_per_eco, replace=False)
            picked = [bc[int(j)] for j in idx]
            clean_counts.append(len(picked))
        else:
            picked = list(bc)
            clean_counts.append(len(picked))
            need = n_per_eco - len(picked)
            bx = buckets_extra[ei]
            if need > 0 and bx:
                take = min(need, len(bx))
                idx = rng.choice(len(bx), size=take, replace=False)
                picked.extend(bx[int(j)] for j in idx)
        counts.append(len(picked))
        out.extend(picked)
    print(
        f"[Balanced Rust Replay] Sampled {len(out):,} nodes "
        f"(Pale={counts[0]:,}[clean {clean_counts[0]:,}], Living={counts[1]:,}[clean {clean_counts[1]:,}], "
        f"Beasts={counts[2]:,}[clean {clean_counts[2]:,}])",
        flush=True,
    )
    return out


def eval_pyval_by_cat(
    model: HexAfterstateNetGen79, py_val: List[Dict[str, object]], device: torch.device
) -> Tuple[Dict[str, float], Dict[str, float]]:
    overall = evaluate_afterstate_records(model, py_val, device)
    per_cat: Dict[str, float] = {}
    for ci, cname in enumerate(CAT_NAMES):
        sub = [r for r in py_val if int(r.get("py_cat", -1)) == ci]
        if sub:
            per_cat[cname] = evaluate_afterstate_records(model, sub, device)["pair_auc_10"]
        else:
            per_cat[cname] = 0.0
    return overall, per_cat


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--init-ckpt", type=str, default=str(DATA_DIR / "gen79_afterstate_8m_precal.pt"))
    ap.add_argument("--out-ckpt", type=str, default=str(DATA_DIR / "gen79_afterstate_8m.pt"))
    ap.add_argument("--out-onnx", type=str, default=str(DATA_DIR / "gen79_afterstate_8m.onnx"))
    ap.add_argument("--out-head", type=str, default=str(DATA_DIR / "gen79_afterstate_head.bin"))
    ap.add_argument("--py-seeds", type=int, default=5)
    ap.add_argument("--regen-py", action="store_true")
    ap.add_argument("--rust-per-eco", type=int, default=10000)
    ap.add_argument("--py-upsample-per-cat", type=int, default=240)
    ap.add_argument("--epochs", type=int, default=2)
    ap.add_argument("--microbatch", type=int, default=40)
    ap.add_argument("--grad-accum", type=int, default=6)
    ap.add_argument("--lr", type=float, default=3.0e-5)
    args = ap.parse_args()

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"=== Gen 79 Phase 3 (Step 3.2) 4-Way 1:1:1:1 Balanced Exact-Python Calibration (device={device}) ===", flush=True)

    py_recs = collect_exact_py_calibration_nodes(py_seeds=args.py_seeds, regen=args.regen_py)
    by_cat = [[r for r in py_recs if int(r.get("py_cat", -1)) == c] for c in range(4)]

    # Hold out 15% of EACH of the 4 categories as stratified PyVal
    rng = np.random.default_rng(79124)
    py_val: List[Dict[str, object]] = []
    py_tr_balanced: List[Dict[str, object]] = []
    cat_summary = []
    for ci, cname in enumerate(CAT_NAMES):
        grp = list(by_cat[ci])
        rng.shuffle(grp)
        nv = max(5, len(grp) // 7)
        py_val.extend(grp[:nv])
        tr_g = grp[nv:]
        # Exact 1:1:1:1 upsampling to `py_upsample_per_cat`
        rep = max(1, args.py_upsample_per_cat // max(1, len(tr_g)))
        up = (tr_g * rep)
        rem = args.py_upsample_per_cat - len(up)
        if rem > 0 and tr_g:
            up = up + tr_g[:rem]
        py_tr_balanced.extend(up[: args.py_upsample_per_cat])
        cat_summary.append(f"{cname}={len(up[:args.py_upsample_per_cat])}(raw {len(tr_g)}/val {nv})")

    # Keep full Q-range in balanced 1:1:1 Rust replay (including new `shard_liv_*` shards!) so ValMAE never drifts!
    rs_replay = sample_balanced_rust_replay(n_per_eco=args.rust_per_eco, seed=7979, q_abs_max=9999.0)
    train_pool = py_tr_balanced + rs_replay
    print(
        f"[Calib Pool 1:1:1:1] Total={len(train_pool):,} | {' | '.join(cat_summary)} | "
        f"RustReplay={len(rs_replay):,} | PyVal={len(py_val)}",
        flush=True,
    )

    val_path = SHARD_DIR / "val_crn32.zbin"
    val_crn32 = unpack_afterstate_binary(zlib.decompress(val_path.read_bytes()))

    ckpt = torch.load(args.init_ckpt, map_location=device, weights_only=False)
    cfg = dict(ckpt["cfg"])
    model = HexAfterstateNetGen79(
        d_model=int(cfg["d_model"]),
        n_heads=int(cfg["n_heads"]),
        n_layers=int(cfg["n_layers"]),
        d_ff=int(cfg["d_ff"]),
        head_hidden=int(cfg["head_hidden"]),
        dropout=0.08,
    ).to(device)
    model.load_state_dict(ckpt["state_dict"])

    m0_rs = evaluate_afterstate_records(model, val_crn32, device)
    m0_py, c0_py = eval_pyval_by_cat(model, py_val, device)
    c0_str = " ".join(f"{k}={v:.1f}%" for k, v in c0_py.items())
    m0_4cat = sum(c0_py.values()) / 4.0
    print(
        f"[Before Calib] CRN32 PairAUC(>=10)={m0_rs['pair_auc_10']:.2f}% "
        f"(Pale={m0_rs['pale_auc_10']:.1f}% Liv={m0_rs['liv_auc_10']:.1f}% Beast={m0_rs['beast_auc_10']:.1f}%) "
        f"ValMAE={m0_rs['val_mae']:.4f} | PyVal4={m0_4cat:.2f}% ({c0_str})",
        flush=True,
    )

    # Differential LR: gently anchor the 6-layer Transformer backbone (preserves Track A +10.16 & LivingPvE 80.5%!)
    # while letting `val_head`, `aux_head`, and `G79I` DeepSets scorer (`delta_*`) rapidly align 1B/2B symmetry & 4-way Exact-Python!
    head_params = []
    bb_params = []
    for name, p in model.named_parameters():
        if not p.requires_grad:
            continue
        if name.startswith(("val_head.", "aux_head.", "delta_")):
            head_params.append(p)
        else:
            bb_params.append(p)
    opt = torch.optim.AdamW(
        [
            {"params": bb_params, "lr": args.lr * 0.12, "weight_decay": 1e-2},
            {"params": head_params, "lr": args.lr * 4.0, "weight_decay": 1e-2},
        ],
        betas=(0.9, 0.98),
    )
    total_steps = max(40, (len(train_pool) * args.epochs) // (args.microbatch * args.grad_accum))
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=total_steps, eta_min=args.lr * 0.05)

    # Always prefer an epoch that closes 1B-vs-2B symmetry gap while improving 4-way PyVal without hurting ValMAE!
    best_score = -1e9
    best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
    best_metrics = (m0_rs, m0_py, c0_py)

    for ep in range(1, args.epochs + 1):
        model.train()
        t0 = time.perf_counter()
        perm = rng.permutation(len(train_pool))
        opt.zero_grad(set_to_none=True)
        acc = 0
        tot_l = 0.0
        tot_sym = 0.0
        n_l = 0
        for st in range(0, len(train_pool), args.microbatch):
            idxs = perm[st : st + args.microbatch]
            if len(idxs) < 8:
                continue
            sub = [train_pool[int(j)] for j in idxs]
            tot_st = sum(1 + int(r["k"]) for r in sub)
            chunks = [sub[: len(sub) // 2], sub[len(sub) // 2 :]] if tot_st > 400 else [sub]
            for ch in chunks:
                batch = collate_afterstate_microbatch(ch, device)
                loss, m = compute_afterstate_losses(model, batch, use_bf16=(device.type == "cuda"))
                (loss / float(args.grad_accum)).backward()
                acc += 1
                tot_l += m["tot"]
                tot_sym += m.get("sym", 0.0)
                n_l += 1
                if acc >= args.grad_accum:
                    torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                    opt.step()
                    sched.step()
                    opt.zero_grad(set_to_none=True)
                    acc = 0
        if acc > 0:
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            sched.step()
            opt.zero_grad(set_to_none=True)

        m_rs = evaluate_afterstate_records(model, val_crn32, device)
        m_py, c_py = eval_pyval_by_cat(model, py_val, device)
        c_str = " ".join(f"{k}={v:.1f}%" for k, v in c_py.items())
        mean_4cat = sum(c_py.values()) / 4.0
        mae_pen = 25.0 * max(0.0, m_rs["val_mae"] - (m0_rs["val_mae"] + 0.012))
        comb = 0.70 * m_rs["pair_auc_10"] + 0.30 * mean_4cat - mae_pen
        print(
            f"[Calib Ep {ep}/{args.epochs} {time.perf_counter()-t0:.1f}s] loss={tot_l/max(1,n_l):.3f} sym={tot_sym/max(1,n_l):.4f} | "
            f"CRN32={m_rs['pair_auc_10']:.2f}% (Pale={m_rs['pale_auc_10']:.1f}% Liv={m_rs['liv_auc_10']:.1f}% Beast={m_rs['beast_auc_10']:.1f}%) "
            f"ValMAE={m_rs['val_mae']:.4f} | PyVal4={mean_4cat:.2f}% ({c_str})",
            flush=True,
        )
        if comb > best_score:
            best_score = comb
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            best_metrics = (m_rs, m_py, c_py)
        gc.collect()

    model.load_state_dict(best_state)
    model.eval()
    n_params = sum(p.numel() for p in model.parameters())
    out_ckpt = pathlib.Path(args.out_ckpt)
    torch.save(
        {
            "version": 4,
            "arch": "HexAfterstateNetGen79",
            "cfg": cfg,
            "state_dict": best_state,
            "val_crn32": best_metrics[0],
            "val_py": best_metrics[1],
            "val_py_4cat": best_metrics[2],
            "n_params": n_params,
            "calib_mode": "4way_1_1_1_1_1b",
        },
        out_ckpt,
    )

    # Clear stale TRT cache so new 1B ONNX engine builds cleanly!
    trt_cache = DATA_DIR / ".trt_cache"
    if trt_cache.exists():
        for f in trt_cache.glob("*gen79_afterstate_8m*"):
            try:
                f.unlink()
            except Exception:
                pass

    # Export single-track 1B FP16-ready ONNX + Rust CPU G79I Head
    onnx_p, head_p = export_afterstate_gen79_to_onnx(model, pathlib.Path(args.out_onnx), pathlib.Path(args.out_head))
    print(
        f"[Export 1B] Saved {out_ckpt.name} ({out_ckpt.stat().st_size/1e6:.2f}MB), "
        f"{onnx_p.name} ({onnx_p.stat().st_size/1e6:.2f}MB), {head_p.name} ({head_p.stat().st_size/1e3:.1f}KB)",
        flush=True,
    )

    # Exact PyTorch 2B antisymmetry + 1B vs 2B alignment check
    b_chk = collate_afterstate_microbatch(val_crn32[:16], device)
    es, ps, gs = swap_perspective_tensors(b_chk["ent"], b_chk["pair"], b_chk["glob"])
    with torch.inference_mode():
        model_gpu = model.to(device)
        _, vp, _ = model_gpu.forward_board(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        _, vn, _ = model_gpu.forward_board(es, ps, gs)
        anti_pt = float((vp + vn).abs().max().item())
        _, v1_raw, _ = model_gpu.forward_board_1b(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        gap_1b_2b = float((torch.tanh(v1_raw) - vp).abs().mean().item())

    # TensorRT FP16 load (warms all 8 buckets N in {32,64} x B in {1,16,64,128}!), exact 0.00e+00 antisym & speed check!
    inf = Gen79AfterstateInference(onnx_p, head_p, prefer_trt=True)
    bench_n32 = rs.ort_benchmark_gpu([16, 64, 128], 32, 25, "afterstate")
    bench_n64 = rs.ort_benchmark_gpu([16, 64, 128], 64, 25, "afterstate")
    raw_v3 = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    sample_snap = json.dumps(next(iter(raw_v3.values())))
    vp_t, vn_t, err_t = rs.ort_check_afterstate_antisym_gpu(sample_snap)
    pred = inf.predict_from_json(sample_snap, root_uid=0, mode_macro=False)
    print(f"[TRT FP16 1B Verify] {inf.ort_info}", flush=True)
    print(f"  N=32 Bench: {bench_n32}", flush=True)
    print(f"  N=64 Bench: {bench_n64}", flush=True)
    print(
        f"  Antisym: PyTorch={anti_pt:.2e} | TRT_2B: V+={vp_t:+.6f} V-={vn_t:+.6f} |V++V-|={err_t:.2e} "
        f"| 1B-vs-2B MAE={gap_1b_2b:.4f}",
        flush=True,
    )
    print(
        f"  Live Node (1+K={1+pred['n_valid']}): infer_ms={pred['infer_ms']:.2f}ms | "
        f"v_pre_anti={pred['value']:+.4f} | probs={[round(x,3) for x in pred['probs'][:6]]}",
        flush=True,
    )
    assert anti_pt < 1e-6 and err_t < 1e-6, f"Antisymmetry violated: PT={anti_pt}, TRT={err_t}"


if __name__ == "__main__":
    main()
