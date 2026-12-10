#!/usr/bin/env python3
"""Gen 83 Cross-Origin PvE Dataset & Benchmark Builder.

Covers all 6 target origins across Early / Mid / Late difficulty tiers:
  1. `Mercenaries`    (普通佣兵: 8 -> 11 -> 12 balanced mixed warband)
  2. `PeasantMilitia` (农民民兵: 12 -> 15 -> 16 wide frontline + polearm/xbow backline, strictly PvE `is_mirror=False`)
  3. `Gladiators`     (角斗士: 5 -> 9 -> 12 3-core arena champions + compact elite support)
  4. `LoneWolf`       (独狼: 4 -> 8 -> 12 1 elite Hedge Knight core -> elite knight retinue)
  5. `DavkulCultists` (达库尔教徒: 9 -> 11 -> 12 high-resolve Fearsome/sacrifice-endurance cultists)
  6. `PaleSovereign`  (亡灵主宰: 7 pre-oath -> 9 Mid Champ/Scourge -> 9+ Late Champ/Scourge/Soulbound)

Strict Group & Split Isolation:
  - `train`    (180 battles = 6 x 30: Early 10 / Mid 10 / Late 10): seeds 2601..2699, `TRAIN_SEEDS` enemy pool.
  - `dev`      ( 48 battles = 6 x  8: Early  2 / Mid  3 / Late  3): seeds 1601..1699, `TRAIN_SEEDS` enemy pool, separate campaign/formation group.
  - `blind300` (300 battles = 6 x 50: Early 15 / Mid 20 / Late 15): seeds 9101..9399, `HOLDOUT_SEEDS` enemy pool + held-out transfer formation family (generated ONLY in Stage 4!).
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import pathlib
import random
import sys
from typing import Dict, List, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.build_living_track_b import (
    HOLDOUT_SEEDS,
    TRAIN_SEEDS,
    _extract_split_enemy_pool,
    _gen_living_b_map,
    _map_md5,
    _pick_tiles,
    build_living_b_earlymid_9,
    build_living_b_glad_elite_12,
    build_living_b_midlate_12,
    build_living_b_peasant_16,
)
from tools.headless_bb.build_track_d import (
    _ammo_arrows,
    _ammo_bolts,
    _build_actor,
    _clone_enemy,
    _make_direwolf,
    _make_hyena,
    _make_item,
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

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"

ALL_SIX_ORIGINS = (
    "Mercenaries",
    "PeasantMilitia",
    "Gladiators",
    "LoneWolf",
    "DavkulCultists",
    "PaleSovereign",
)


def _w_qatal() -> dict:
    return _make_item(
        "weapon.qatal_dagger",
        "scripts/items/weapons/oriental/qatal_dagger",
        is_melee=True,
        wep_types=["Dagger"],
        stam=-4,
        dmin=30,
        dmax=45,
        am=0.70,
        dm=0.25,
        reach=2,
    )


# ---------------------------------------------------------------------------
# Origin Roster Builders (Early / Mid / Late + Held-Out Transfer Formation)
# ---------------------------------------------------------------------------

def _adjust_built_actor(
    a: dict,
    uid: int,
    xy: Tuple[int, int],
    *,
    hp_add: int = 0,
    brav_add: int = 0,
    fat_add: int = 0,
    msk_add: int = 0,
    mdef_add: int = 0,
    arm_scale: float = 1.0,
    add_perks: Tuple[str, ...] = (),
) -> dict:
    a["id"] = uid
    a["slot"] = uid
    a["x"] = int(xy[0])
    a["y"] = int(xy[1])
    if hp_add != 0:
        a["hp"] = max(35, int(a["hp"] + hp_add))
        a["hpMax"] = a["hp"]
    if fat_add != 0:
        a["fatMax"] = max(50, int(a["fatMax"] + fat_add))
        if "baseProps" in a and "stam" in a["baseProps"]:
            a["baseProps"]["stam"] = max(50, int(a["baseProps"]["stam"] + fat_add))
    if brav_add != 0:
        if "props" in a:
            a["props"]["brav"] = int(a["props"].get("brav", 50) + brav_add)
        if "baseProps" in a:
            a["baseProps"]["brav"] = int(a["baseProps"].get("brav", 50) + brav_add)
    if msk_add != 0:
        if "props" in a:
            a["props"]["msk"] = max(40, int(a["props"].get("msk", 60) + msk_add))
        if "baseProps" in a:
            a["baseProps"]["msk"] = max(40, int(a["baseProps"].get("msk", 60) + msk_add))
    if mdef_add != 0:
        if "props" in a:
            a["props"]["mdef"] = int(a["props"].get("mdef", 10) + mdef_add)
        if "baseProps" in a:
            a["baseProps"]["mdef"] = int(a["baseProps"].get("mdef", 10) + mdef_add)
    if abs(arm_scale - 1.0) > 1e-4:
        its = a.get("items", {})
        if isinstance(its, dict):
            is_human = "human" in a.get("flags", []) or a.get("cls") == "player"
            for slot_k, bp_k, bp_mk in (("body", "bodyArm", "bodyArmMax"), ("head", "headArm", "headArmMax")):
                it = its.get(slot_k)
                if isinstance(it, dict) and int(it.get("cond", 0)) > 0:
                    nc = max(35, int(round(int(it["cond"]) * arm_scale)))
                    it["cond"] = nc
                    it["condMax"] = nc
                    if "baseProps" in a and is_human:
                        # Equipped human armor lives solely in `items`, never duplicated in `baseProps`.
                        a["baseProps"][bp_k] = 0
                        a["baseProps"][bp_mk] = 0
                elif "baseProps" in a and int(a["baseProps"].get(bp_k, 0)) > 0:
                    nc = max(20, int(round(int(a["baseProps"][bp_k]) * arm_scale)))
                    a["baseProps"][bp_k] = nc
                    a["baseProps"][bp_mk] = nc
    pks = a.setdefault("perks", [])
    for pk in add_perks:
        if pk not in pks:
            pks.append(pk)
    return a


def build_mercenaries_roster(tier: str, tiles: List[Tuple[int, int]], transfer: bool = False) -> List[dict]:
    if tier == "early":
        base = build_living_b_earlymid_9(tiles[:9])[:8]
        return [_adjust_built_actor(a, i, tiles[i]) for i, a in enumerate(base)]
    if tier == "mid":
        base = build_living_b_midlate_12(tiles[:12])[:11]
        return [_adjust_built_actor(a, i, tiles[i], msk_add=-5, arm_scale=0.86) for i, a in enumerate(base)]
    base = build_living_b_midlate_12(tiles[:12])
    if transfer:
        # Held-out Hybrid Phalanx transfer formation: 3 Shield-Sword/Spear front + extra Thrower bag
        base[4] = _build_actor(
            4, "P", "PhalanxSword", "player", tiles[4],
            hp=92, fat_max=126, msk=82, rsk=35, mdef=30, rdef=12, brav=62, init=102,
            body_cond=250, head_cond=230, body_stam=-27, head_stam=-13,
            main=_w_noble_sword(), off=_sh_heater(), ammo=None, bag=[_t_net()],
            perks=["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.duelist"],
        )
        base[6]["items"]["bag"] = [_w_heavy_jav(), _t_net()]
    return base


def build_peasant_roster(tier: str, tiles: List[Tuple[int, int]], transfer: bool = False) -> List[dict]:
    if tier == "early":
        specs = [
            ("MilitiaSp1", 70, 106, 58, 32, 12, 6, 48, 102, 110, 95, -11, -5, _w_militia_spear(), _sh_wooden(), None, [_t_net()], ["perk.colossus", "perk.fast_adaption"]),
            ("MilitiaSp2", 70, 106, 58, 32, 12, 6, 48, 102, 110, 95, -11, -5, _w_militia_spear(), _sh_wooden(), None, [], ["perk.colossus", "perk.fast_adaption"]),
            ("MilitiaSp3", 68, 104, 57, 32, 11, 6, 46, 100, 105, 90, -10, -4, _w_boar_spear(), _sh_wooden(), None, [_t_net()], ["perk.colossus", "perk.rotation"]),
            ("MilitiaSp4", 68, 104, 56, 32, 11, 6, 46, 100, 105, 90, -10, -4, _w_militia_spear(), _sh_wooden(), None, [], ["perk.colossus", "perk.rotation"]),
            ("MilitiaMc1", 72, 108, 62, 32, 10, 6, 48, 104, 115, 95, -12, -5, _w_morning_star(), _sh_wooden(), None, [], ["perk.colossus", "perk.gifted"]),
            ("MilitiaMc2", 72, 108, 62, 32, 10, 6, 48, 104, 110, 95, -11, -5, _w_morning_star(), None, None, [_t_net()], ["perk.dodge", "perk.quick_hands"]),
            ("MilitiaFork1", 64, 104, 62, 36, 8, 6, 46, 106, 85, 75, -7, -3, _w_pitchfork(), None, None, [], ["perk.fast_adaption", "perk.pathfinder"]),
            ("MilitiaFork2", 64, 104, 62, 36, 8, 6, 46, 106, 85, 75, -7, -3, _w_pitchfork(), None, None, [], ["perk.fast_adaption", "perk.pathfinder"]),
            ("MilitiaPike", 66, 104, 64, 36, 8, 6, 48, 106, 90, 80, -8, -4, _w_pike(), None, None, [_t_net()], ["perk.quick_hands", "perk.mastery.polearm"]),
            ("MilitiaBan", 68, 108, 60, 34, 8, 8, 72, 104, 95, 85, -9, -4, _w_banner(), None, None, [_w_battle_whip()], ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands"]),
            ("MilitiaJav", 62, 102, 54, 68, 6, 10, 46, 112, 80, 70, -6, -3, _w_javelin(), None, None, [_w_javelin(), _w_arming_sword()], ["perk.quick_hands", "perk.fast_adaption", "perk.mastery.throwing"]),
            ("MilitiaXbow", 62, 100, 48, 68, 6, 10, 46, 110, 80, 70, -6, -3, _w_light_xbow(), None, _ammo_bolts(), [_w_arming_sword()], ["perk.bullseye", "perk.quick_hands"]),
        ]
        return [
            _build_actor(i, "P", nm, "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd,
                         brav=br, init=ini, body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
                         main=mh, off=oh, ammo=am, bag=bg, perks=pks, nimble_mult=1.0)
            for i, (nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks) in enumerate(specs)
        ]
    if tier == "mid":
        base = build_living_b_peasant_16(tiles[:16])[:15]
        return [_adjust_built_actor(a, i, tiles[i], msk_add=-5, arm_scale=0.84) for i, a in enumerate(base)]
    base = build_living_b_peasant_16(tiles[:16])
    if transfer:
        base[10]["items"]["bag"] = [_w_heavy_jav(), _t_net()]
        base[11]["items"]["bag"] = [_w_heavy_jav(), _t_net()]
    return base


def build_gladiators_roster(tier: str, tiles: List[Tuple[int, int]], transfer: bool = False) -> List[dict]:
    if tier == "early":
        specs = [
            ("GladBear", 88, 122, 72, 35, 24, 10, 62, 104, 185, 170, -20, -10, _w_morning_star(), _sh_heater(), None, [_t_net()],
             ["perk.colossus", "perk.rotation", "perk.underdog", "perk.mastery.mace"]),
            ("GladLion", 84, 118, 82, 38, 22, 10, 60, 128, 115, 105, -9, -5, _w_greatsword(), None, None, [_w_battle_whip()],
             ["perk.dodge", "perk.relentless", "perk.nimble", "perk.quick_hands", "perk.rf_decisive"]),
            ("GladViper", 80, 118, 84, 40, 24, 12, 58, 134, 110, 100, -8, -4, _w_qatal(), None, None, [_t_net(), _w_military_cleaver()],
             ["perk.dodge", "perk.relentless", "perk.nimble", "perk.duelist", "perk.quick_hands", "perk.overwhelm"]),
            ("ArenaPole", 74, 110, 74, 38, 12, 8, 76, 110, 115, 100, -10, -5, _w_banner(), None, None, [_w_billhook(), _t_net()],
             ["perk.rally_the_troops", "perk.quick_hands", "perk.nimble", "perk.mastery.polearm"]),
            ("ArenaThrow", 70, 110, 64, 80, 12, 14, 52, 118, 100, 90, -8, -4, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_arming_sword()],
             ["perk.nimble", "perk.quick_hands", "perk.duelist", "perk.mastery.throwing"]),
        ]
        return [
            _build_actor(i, "P", nm, "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd,
                         brav=br, init=ini, body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
                         main=mh, off=oh, ammo=am, bag=bg, perks=pks,
                         nimble_mult=0.50 if "perk.nimble" in pks else 1.0)
            for i, (nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks) in enumerate(specs)
        ]
    if tier == "mid":
        base = build_living_b_glad_elite_12(tiles[:12])[:9]
        return [_adjust_built_actor(a, i, tiles[i], msk_add=-3, arm_scale=0.90) for i, a in enumerate(base)]
    base = build_living_b_glad_elite_12(tiles[:12])
    if transfer:
        base[6]["items"]["bag"] = [_w_heavy_jav(), _t_net()]
    return base


def build_lone_wolf_roster(tier: str, tiles: List[Tuple[int, int]], transfer: bool = False) -> List[dict]:
    lw_core = (
        "LoneWolfKnight", 106, 134, 94, 38, 34, 14, 74, 108, 285, 270, -30, -15,
        _w_greatsword(), None, None, [_w_billhook()],
        ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.underdog", "perk.reach_advantage",
         "perk.quick_hands", "perk.mastery.sword", "perk.pathfinder", "perk.lone_wolf"],
    )
    if tier == "early":
        specs = [
            lw_core,
            ("SquireTank", 82, 118, 68, 35, 22, 10, 58, 102, 175, 160, -19, -9, _w_fighting_spear(), _sh_heater(), None, [_t_net()],
             ["perk.colossus", "perk.rotation", "perk.underdog", "perk.rf_shield_sergeant"]),
            ("SquirePole", 78, 114, 76, 38, 14, 10, 56, 110, 125, 110, -11, -6, _w_billhook(), None, None, [_w_battle_whip(), _t_net()],
             ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.pathfinder"]),
            ("SquireHybrid", 76, 114, 68, 82, 14, 14, 54, 116, 115, 105, -9, -5, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_noble_sword()],
             ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing"]),
        ]
    elif tier == "mid":
        specs = [
            lw_core,
            ("KnightTank1", 96, 128, 74, 35, 34, 14, 66, 102, 255, 235, -28, -14, _w_fighting_spear(), _sh_heater(), None, [_t_net()],
             ["perk.rf_shield_sergeant", "perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog"]),
            ("KnightHam2H", 94, 128, 88, 35, 28, 10, 64, 104, 255, 235, -28, -14, _w_2h_hammer(), None, None, [],
             ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.mastery.hammer", "perk.underdog"]),
            ("KnightMace2H", 94, 128, 88, 35, 28, 10, 64, 104, 255, 235, -28, -14, _w_2h_flanged_mace(), None, None, [_w_billhook()],
             ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands", "perk.mastery.mace"]),
            ("KnightAxe2H", 92, 126, 88, 35, 26, 10, 62, 104, 245, 225, -26, -13, _w_greataxe(), None, None, [],
             ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.underdog", "perk.rf_decisive"]),
            ("KnightBanner", 88, 122, 78, 40, 18, 14, 104, 110, 155, 135, -14, -7, _w_banner(), None, None, [_w_battle_whip(), _t_net()],
             ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble"]),
            ("KnightThrow", 80, 118, 74, 88, 16, 16, 58, 120, 115, 105, -9, -5, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_noble_sword(), _t_net()],
             ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk"]),
            ("KnightXbow", 78, 116, 66, 88, 14, 16, 58, 116, 115, 105, -9, -5, _w_heavy_xbow(), None, _ammo_bolts(), [_w_billhook(), _t_net()],
             ["perk.nimble", "perk.bullseye", "perk.quick_hands", "perk.mastery.crossbow", "perk.berserk"]),
        ]
    else:
        base = build_living_b_midlate_12(tiles[:12])
        base[0] = _build_actor(
            0, "P", lw_core[0], "player", tiles[0],
            hp=112, fat_max=136, msk=96, rsk=38, mdef=36, rdef=14, brav=78, init=108,
            body_cond=300, head_cond=285, body_stam=-32, head_stam=-16,
            main=_w_greatsword(), off=None, ammo=None, bag=[_w_billhook()],
            perks=lw_core[17], nimble_mult=1.0,
        )
        for j in (1, 2, 3, 4):
            _adjust_built_actor(base[j], j, tiles[j], hp_add=8, msk_add=4, mdef_add=3, arm_scale=1.08)
        if transfer:
            base[5] = _build_actor(
                5, "P", "KnightPhalanx", "player", tiles[5],
                hp=96, fat_max=128, msk=86, rsk=35, mdef=32, rdef=14, brav=66, init=102,
                body_cond=265, head_cond=245, body_stam=-28, head_stam=-14,
                main=_w_noble_sword(), off=_sh_kite(), ammo=None, bag=[_t_net()],
                perks=["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog"],
            )
        return base
    return [
        _build_actor(i, "P", nm, "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd,
                     brav=br, init=ini, body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
                     main=mh, off=oh, ammo=am, bag=bg, perks=pks,
                     nimble_mult=0.48 if "perk.nimble" in pks else 1.0)
        for i, (nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks) in enumerate(specs)
    ]


def build_davkul_roster(tier: str, tiles: List[Tuple[int, int]], transfer: bool = False) -> List[dict]:
    if tier == "early":
        base = build_living_b_earlymid_9(tiles[:9])
        return [
            _adjust_built_actor(
                a, i, tiles[i], hp_add=8, brav_add=22,
                add_perks=("perk.fortified_mind", "perk.fearsome", "perk.nine_lives"),
            )
            for i, a in enumerate(base)
        ]
    if tier == "mid":
        base = build_living_b_midlate_12(tiles[:12])[:11]
        return [
            _adjust_built_actor(
                a, i, tiles[i], hp_add=10, brav_add=28, fat_add=8, msk_add=-3, arm_scale=0.90,
                add_perks=("perk.fortified_mind", "perk.fearsome", "perk.hold_out"),
            )
            for i, a in enumerate(base)
        ]
    base = [
        _adjust_built_actor(
            a, i, tiles[i], hp_add=18, brav_add=34, fat_add=12,
            add_perks=("perk.fortified_mind", "perk.fearsome", "perk.hold_out"),
        )
        for i, a in enumerate(build_living_b_midlate_12(tiles[:12]))
    ]
    if transfer:
        base[3]["items"]["bag"] = [_w_heavy_jav(), _t_net()]
    return base


def _extract_pale_player_templates(split_seeds: Tuple[int, ...]) -> Dict[str, dict]:
    tags = tuple(f"_s{s}_" for s in split_seeds)
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]

    early_src = next(sn for k, sn in sorted(early_raw.items()) if any(t in k for t in tags))
    champ_src = next(sn for k, sn in sorted(v3_raw.items()) if k.startswith("champ_") and any(t in k for t in tags))
    scourge_src = next(sn for k, sn in sorted(v3_raw.items()) if k.startswith("scourge_") and any(t in k for t in tags))
    return {"early": early_src, "champ": champ_src, "scourge": scourge_src}


def place_pale_roster(src_snap: dict, tiles: List[Tuple[int, int]], scale_mid: bool = False) -> Tuple[List[dict], dict, int]:
    p_orig = [copy.deepcopy(a) for a in src_snap["actors"] if a.get("side") == "P"]
    out = []
    for i, a in enumerate(p_orig[: len(tiles)]):
        is_chief = "isChief" in a.get("flags", [])
        _adjust_built_actor(a, i, tiles[i], arm_scale=(0.86 if (scale_mid and not is_chief) else 1.0))
        out.append(a)
    return out, copy.deepcopy(src_snap.get("templates", {})), int(src_snap.get("oath", 0))


# ---------------------------------------------------------------------------
# Calibrated Enemy Camps across Early / Mid / Late & Origin Roster Sizes
# ---------------------------------------------------------------------------

def build_gen83_enemy_camp(
    camp: str,
    tiles: List[Tuple[int, int]],
    start_uid: int,
    epool: Dict[str, dict],
) -> Tuple[List[dict], str]:
    """Return `(enemy_actors, enemy_family)` calibrated to each origin & tier."""
    out: List[dict] = []

    def _add(cls_list: List[str]):
        for c in cls_list:
            if len(out) >= len(tiles):
                break
            proto = epool.get(c)
            if proto is None:
                proto = next((v for k, v in epool.items() if c.split("_")[0] in k), next(iter(epool.values())))
            out.append(_clone_enemy(proto, start_uid + len(out), tiles[len(out)]))

    # Early camps (exact midpoint calibrated to ~62-66% baseline PvE difficulty matching Blind82 62.9%)
    if camp == "Nomad_E6":
        _add(["nomad_outlaw"] * 3 + ["nomad_cutthroat"] * 3 + ["nomad_archer"] * 1)
        return out, "Nomads"
    if camp == "Beasts_E6":
        for _ in range(4):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=False))
        for _ in range(3):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
        return out, "Beasts"
    if camp == "Noble_E6":
        _add(["footman"] * 3 + ["billman"] * 2 + ["arbalester"] * 2)
        return out, "Nobles"
    if camp == "Nomad_EM10":
        _add(["nomad_outlaw"] * 6 + ["nomad_cutthroat"] * 3 + ["nomad_archer"] * 2)
        return out, "Nomads"
    if camp == "Undead_EM11":
        _add(["zombie"] * 3 + ["zombie_yeoman"] * 4 + ["zombie_knight"] * 2 + ["necromancer"] * 1)
        return out, "Undead"
    if camp == "Beasts_EM10":
        out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(5):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=False))
        for _ in range(5):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
        return out, "Beasts"
    if camp == "Nomad_PeasE13":
        _add(["nomad_outlaw"] * 7 + ["nomad_cutthroat"] * 4 + ["nomad_archer"] * 3)
        return out, "Nomads"

    # Mid camps
    if camp == "Noble_M12":
        _add(["footman"] * 3 + ["rf_footman_heavy"] * 2 + ["billman"] * 3 + ["arbalester"] * 3 + ["greatsword"] * 1)
        return out, "Nobles"
    if camp == "Nomad_M13":
        _add(["nomad_outlaw"] * 6 + ["nomad_archer"] * 3 + ["nomad_leader"] * 1 + ["executioner"] * 1 + ["desert_devil"] * 1)
        return out, "Nomads"
    if camp == "Orc_M11":
        _add(["orc_warrior"] * 4 + ["orc_berserker"] * 2 + ["orc_young"] * 5 + ["orc_warlord"] * 1)
        return out, "Orcs"
    if camp == "Southern_M13":
        _add(["conscript"] * 5 + ["conscript_polearm"] * 3 + ["gunner"] * 2 + ["assassin"] * 1 + ["officer"] * 1)
        return out, "Southern"
    if camp == "Undead_M14":
        _add(["zombie_knight"] * 5 + ["rf_zombie_hero"] * 2 + ["zombie_yeoman"] * 4 + ["ghost"] * 1 + ["necromancer"] * 1)
        return out, "Undead"
    if camp == "Orc_PeasM15":
        _add(["orc_warrior"] * 5 + ["orc_berserker"] * 4 + ["orc_young"] * 5 + ["orc_warlord"] * 1)
        return out, "Orcs"

    # Late camps
    if camp == "Noble_L16":
        _add(["rf_footman_heavy"] * 5 + ["rf_billman_heavy"] * 4 + ["rf_arbalester_heavy"] * 4 + ["greatsword"] * 2 + ["knight"] * 1)
        return out, "Nobles"
    if camp == "Nomad_L15":
        _add(["nomad_outlaw"] * 6 + ["nomad_archer"] * 4 + ["nomad_leader"] * 2 + ["executioner"] * 1 + ["desert_devil"] * 1)
        return out, "Nomads"
    if camp == "Southern_L15":
        _add(["conscript"] * 5 + ["conscript_polearm"] * 3 + ["gunner"] * 3 + ["assassin"] * 2 + ["officer"] * 2)
        return out, "Southern"
    if camp == "Necro_L17":
        _add(["zombie_knight"] * 6 + ["rf_zombie_hero"] * 4 + ["zombie_yeoman"] * 3 + ["ghost"] * 2 + ["rf_banshee"] * 1 + ["necromancer"] * 1)
        return out, "Undead"
    if camp == "Orc_L15":
        _add(["orc_warrior"] * 6 + ["orc_berserker"] * 4 + ["orc_young"] * 4 + ["orc_warlord"] * 1)
        return out, "Orcs"
    if camp == "Orc_PeasL18":
        _add(["orc_warrior"] * 8 + ["orc_berserker"] * 4 + ["orc_young"] * 5 + ["orc_warlord"] * 1)
        return out, "Orcs"
    if camp == "Noble_PeasL18":
        _add(["rf_footman_heavy"] * 6 + ["rf_billman_heavy"] * 5 + ["rf_arbalester_heavy"] * 4 + ["greatsword"] * 2 + ["knight"] * 1)
        return out, "Nobles"
    if camp == "Beasts_L_Unhold":
        for _ in range(3):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(6):
            out.append(_make_hyena(start_uid + len(out), tiles[len(out)], frenzied=True))
        return out, "Beasts"

    raise ValueError(f"Unknown Gen 83 camp: {camp}")


ORIGIN_TIER_CAMPS: Dict[Tuple[str, str], List[Tuple[str, str]]] = {
    ("Mercenaries", "early"): [("Nomad_EM10", "desert"), ("Noble_E6", "plains"), ("Undead_EM11", "hills"), ("Beasts_EM10", "plains")],
    ("Mercenaries", "mid"): [("Noble_M12", "plains"), ("Nomad_M13", "desert"), ("Orc_M11", "hills"), ("Southern_M13", "desert")],
    ("Mercenaries", "late"): [("Noble_L16", "plains"), ("Southern_L15", "desert"), ("Necro_L17", "hills"), ("Beasts_L_Unhold", "snow")],

    ("PeasantMilitia", "early"): [("Nomad_PeasE13", "desert"), ("Undead_EM11", "plains"), ("Beasts_EM10", "hills")],
    ("PeasantMilitia", "mid"): [("Orc_PeasM15", "hills"), ("Undead_M14", "plains"), ("Southern_M13", "desert")],
    ("PeasantMilitia", "late"): [("Orc_PeasL18", "hills"), ("Necro_L17", "plains"), ("Noble_PeasL18", "plains"), ("Southern_L15", "desert")],

    ("Gladiators", "early"): [("Nomad_E6", "desert"), ("Beasts_E6", "plains"), ("Noble_E6", "hills")],
    ("Gladiators", "mid"): [("Nomad_M13", "desert"), ("Southern_M13", "hills"), ("Orc_M11", "plains")],
    ("Gladiators", "late"): [("Nomad_L15", "desert"), ("Southern_L15", "hills"), ("Noble_L16", "plains"), ("Beasts_L_Unhold", "snow")],

    ("LoneWolf", "early"): [("Nomad_E6", "desert"), ("Beasts_E6", "plains"), ("Noble_E6", "hills")],
    ("LoneWolf", "mid"): [("Noble_M12", "plains"), ("Orc_M11", "hills"), ("Undead_M14", "plains")],
    ("LoneWolf", "late"): [("Orc_L15", "hills"), ("Noble_L16", "plains"), ("Necro_L17", "hills"), ("Beasts_L_Unhold", "snow")],

    ("DavkulCultists", "early"): [("Nomad_EM10", "desert"), ("Undead_EM11", "hills"), ("Beasts_EM10", "plains")],
    ("DavkulCultists", "mid"): [("Noble_M12", "plains"), ("Nomad_M13", "desert"), ("Orc_M11", "hills")],
    ("DavkulCultists", "late"): [("Noble_L16", "plains"), ("Southern_L15", "desert"), ("Orc_L15", "hills"), ("Beasts_L_Unhold", "snow")],

    ("PaleSovereign", "early"): [("Nomad_E6", "desert"), ("Noble_E6", "plains"), ("Beasts_E6", "hills")],
    ("PaleSovereign", "mid"): [("Noble_M12", "plains"), ("Nomad_M13", "desert"), ("Orc_M11", "hills"), ("Undead_M14", "hills")],
    ("PaleSovereign", "late"): [("Noble_L16", "plains"), ("Southern_L15", "desert"), ("Necro_L17", "hills"), ("Orc_L15", "hills")],
}


def build_origin_split(split: str) -> dict:
    assert split in ("train", "dev", "blind300")
    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]

    if split in ("train", "dev"):
        proto_seeds = TRAIN_SEEDS
    else:
        proto_seeds = HOLDOUT_SEEDS

    epool = _extract_split_enemy_pool(v3_raw, early_raw, proto_seeds)
    pale_tmpls = _extract_pale_player_templates(proto_seeds)

    if split == "train":
        tier_counts = [("early", 10), ("mid", 10), ("late", 10)]
        seed_base = 2600
        seed_off = 831000
        camp_group = "G83_TrainGroup"
        out_path = DATA_DIR / "snapshots_train_cross_origin_gen83.json"
    elif split == "dev":
        tier_counts = [("early", 2), ("mid", 3), ("late", 3)]
        seed_base = 1600
        seed_off = 832000
        camp_group = "G83_DevGroup"
        out_path = DATA_DIR / "snapshots_dev_cross_origin_gen83.json"
    else:
        tier_counts = [("early", 15), ("mid", 20), ("late", 15)]
        seed_base = 9100
        seed_off = 839000
        camp_group = "G83_Blind300Group"
        out_path = DATA_DIR / "snapshots_blind_cross_origin_gen83.json"

    prior_md5s = set()
    prior_files = 0
    for pf in sorted(DATA_DIR.glob("snapshots_*.json")):
        if pf.resolve() == out_path.resolve():
            continue
        d = json.loads(pf.read_text("utf-8"))
        prior_md5s |= {_map_md5(s) for s in d.get("snapshots", {}).values()}
        prior_files += 1

    snaps: Dict[str, dict] = {}
    used_md5s = set()

    for oi, origin in enumerate(ALL_SIX_ORIGINS):
        seq_idx = 0
        for tier, n_need in tier_counts:
            camp_list = ORIGIN_TIER_CAMPS[(origin, tier)]
            for ti in range(n_need):
                seq_idx += 1
                sd = seed_base + oi * 100 + seq_idx
                camp_name, theme_pref = camp_list[ti % len(camp_list)]
                # In blind300, last 3 late battles per non-Pale origin use the held-out TransferPhalanx formation!
                use_transfer = (split == "blind300" and tier == "late" and ti >= n_need - 3 and origin != "PaleSovereign")
                salt = 0
                while True:
                    rng = random.Random(
                        int(hashlib.sha256(f"g83:{split}:{origin}:{tier}:{camp_name}:{sd}:{seed_off}:{salt}".encode()).hexdigest()[:8], 16)
                    )
                    smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                    m_md5 = _map_md5({"map": smap})
                    if m_md5 not in prior_md5s and m_md5 not in used_md5s:
                        used_md5s.add(m_md5)
                        break
                    salt += 1

                p_tiles = _pick_tiles(smap, "P", 18, rng)
                e_tiles = _pick_tiles(smap, "E", 20, rng)

                templates = {}
                oath = 0
                corpse_pool = 0
                if origin == "Mercenaries":
                    p_actors = build_mercenaries_roster(tier, p_tiles, transfer=use_transfer)
                elif origin == "PeasantMilitia":
                    p_actors = build_peasant_roster(tier, p_tiles, transfer=use_transfer)
                elif origin == "Gladiators":
                    p_actors = build_gladiators_roster(tier, p_tiles, transfer=use_transfer)
                elif origin == "LoneWolf":
                    p_actors = build_lone_wolf_roster(tier, p_tiles, transfer=use_transfer)
                elif origin == "DavkulCultists":
                    p_actors = build_davkul_roster(tier, p_tiles, transfer=use_transfer)
                else:
                    if tier == "early":
                        p_actors, templates, oath = place_pale_roster(pale_tmpls["early"], p_tiles, scale_mid=False)
                        corpse_pool = 0
                    else:
                        use_scourge = (ti % 2 == 1)
                        src_p = pale_tmpls["scourge" if use_scourge else "champ"]
                        p_actors, templates, oath = place_pale_roster(src_p, p_tiles, scale_mid=(tier == "mid"))
                        corpse_pool = (0, 2, 6, 11, 14)[(ti + oi) % 5] if use_scourge else 0

                e_actors, enemy_family = build_gen83_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                form_name = (
                    f"{origin}_{tier}_TransferPhalanx"
                    if use_transfer
                    else (f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}" if origin == "PaleSovereign" else f"{origin}_{tier}_Std")
                )
                key = f"g83_{split}_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": f"g83_{split}",
                    "split": split,
                    # All 8 required explicit metadata tags (`Gen 83方案.md` Section 5.1):
                    "origin": origin,
                    "campaign": f"{camp_group}_{origin}_{tier}_{(ti % 2) + 1}",
                    "formation": form_name,
                    "enemy_family": enemy_family,
                    "terrain": tname,
                    "difficulty": tier,
                    "opponent_policy": "VanillaReforgedPolicy",
                    "is_mirror": False,
                    # Engine compatibility fields:
                    "camp": camp_name,
                    "seed": sd,
                    "oath": oath,
                    "corpsePool": corpse_pool,
                    "templates": templates,
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    ov = used_md5s & prior_md5s
    assert len(ov) == 0, f"FATAL MD5 overlap in {split}: {ov}"
    assert len(used_md5s) == len(snaps)

    bundle = {
        "version": f"gen83_cross_origin_{split}_v1",
        "split": split,
        "sealed_blind": split == "blind300",
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "checked_prior_files": prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 83 [{split}] Cross-Origin PvE bundle: count={len(snaps)} "
        f"unique_maps={len(used_md5s)} prior_overlap=0 checked_files={prior_files} -> {out_path}",
        flush=True,
    )
    return bundle


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=["train", "dev", "blind300"], required=True)
    args = ap.parse_args()
    build_origin_split(args.split)


if __name__ == "__main__":
    main()
