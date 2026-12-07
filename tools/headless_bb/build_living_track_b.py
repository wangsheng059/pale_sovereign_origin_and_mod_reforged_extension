#!/usr/bin/env python3
"""Gen 80 Phase 1: Build Representative Mentor-less Pure-Living Track B (`snapshots_living_track_b_v1.json`).

Replaces retired `Player 1 TEST 1.sav` (which stays strictly read-only as a legacy historical anchor)
with a clean, zero-leakage, 0-third-party-error pure-living benchmark & training snapshot bundle:
  - `LivingB_MidLate12`: Representative 12-man mid/late player warband (2 BF Tanks, 3 2H Bruisers,
    1 Init-Dodge Greatsword, 1 Cleaver-Whip Duelist, 1 Billhook Polearm, 1 Bannerman+Whip,
    1 Thrower-Duelist QH, 1 Heavy Xbow/Jav Hybrid, 1 Warbow Sniper).
  - `LivingB_EarlyMid9`: Representative 9-man early/mid low-to-mid armor player warband (85-135 armor,
    Spearwall/Shields, Morning Star, Nimble Cleaver, 2 Polearms, Bannerman+Whip, Javelin QH, Light Xbow).
  - Strictly split `s606, s707, s808, s909, s1010` (Train, 50 battles) vs `s101, s202, s303, s404, s505`
    (Holdout, 50 battles) with independent procedural hex maps (`0` MD5 overlap vs ALL existing datasets)
    and split-isolated Reforged enemy prototypes + audited Beasts + Goblins.
  - Calibrated so frozen Plan A (Gen 75) baseline win rate lands squarely in the `45%-70%` gradient band.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import copy
import hashlib
import json
import pathlib
import random
import sys
from collections import Counter, defaultdict
from typing import Dict, List, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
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
from tools.headless_bb.cli_bench import load_gen75_anchor, summarize_results, undead_gate_score
from tools.headless_bb.engine import HeadlessBattle

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
OUT_PATH = DATA_DIR / "snapshots_living_track_b_v1.json"

HOLDOUT_SEEDS = (101, 202, 303, 404, 505)
TRAIN_SEEDS = (606, 707, 808, 909, 1010)


def _map_md5(snap: dict) -> str:
    m = snap["map"]
    raw = json.dumps(
        {
            "w": m["width"],
            "h": m["height"],
            "n": bool(m.get("isNight", False)),
            "t": [[r[0], r[1], r[2], r[4], r[5], r[6]] for r in m["tiles"]],
        },
        separators=(",", ":"),
    ).encode("utf-8")
    return hashlib.md5(raw).hexdigest()


def _gen_living_b_map(rng: random.Random, theme_pref: str, width: int = 28, height: int = 22) -> Tuple[dict, str]:
    theme_map = {"plains": 0, "desert": 1, "hills": 2, "snow": 3}
    theme_id = theme_map.get(theme_pref, rng.randint(0, 3))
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
            in_mid = 10 <= x <= width - 11 and 2 <= y <= height - 3
            tt, bad, blk, blos, hide = 0, 0, 0, 0, 0
            r = rng.random()
            if in_mid:
                if theme_id == 1:
                    if r < 0.11:
                        tt, bad = 3, 1
                    elif r < 0.15:
                        blk, blos = 1, 1
                elif theme_id == 2:
                    if r < 0.08:
                        blk, blos = 1, 1
                    elif r < 0.15:
                        hide, tt, bad = 1, 3, 1
                elif theme_id == 3:
                    if r < 0.15:
                        tt, bad = 3, 1
                    elif r < 0.19:
                        blk = 1
                else:
                    if r < 0.05:
                        tt, bad = 3, 1
                    elif r < 0.08:
                        blk, blos = 1, 1
                    elif r < 0.11:
                        hide = 1
            nb_list = [[x + dx, y + dy] for dx, dy in dirs]
            tiles.append([x, y, lvl, tt, bad, blk, blos, nb_list, hide])
    is_night = rng.random() < 0.16
    return {"width": width, "height": height, "isNight": is_night, "tiles": tiles}, theme_name


def _pick_tiles(smap: dict, side: str, count: int, rng: random.Random) -> List[Tuple[int, int]]:
    w, h = int(smap["width"]), int(smap["height"])
    x_lo, x_hi = (7, 10) if side == "P" else (w - 11, w - 7)
    y_lo, y_hi = (3, h - 4)
    cands = [
        (int(row[0]), int(row[1]))
        for row in smap["tiles"]
        if int(row[5]) == 0 and x_lo <= int(row[0]) <= x_hi and y_lo <= int(row[1]) <= y_hi
    ]
    yc = h / 2.0
    if side == "P":
        cands.sort(key=lambda xy: (-xy[0], abs(xy[1] - yc) + rng.random() * 0.45))
    else:
        cands.sort(key=lambda xy: (xy[0], abs(xy[1] - yc) + rng.random() * 0.45))
    return cands[:count]


def build_living_b_midlate_12(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Representative 12-man mid/late standard player pure-living company (Reforged 0.9.3, 0 third-party mods)."""
    specs = [
        ("TankSgt", 98, 130, 72, 35, 34, 14, 66, 102, 260, 240, -28, -14, _w_fighting_spear(), _sh_heater(), None, [_t_net()],
         ["perk.rf_shield_sergeant", "perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("TankFlank", 96, 128, 70, 35, 32, 14, 64, 100, 255, 235, -28, -14, _w_noble_sword(), _sh_kite(), None, [],
         ["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("Hammer2H", 92, 126, 88, 35, 26, 10, 62, 104, 250, 230, -27, -13, _w_2h_hammer(), None, None, [],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.underdog", "perk.mastery.hammer", "perk.pathfinder"]),
        ("Mace2H", 92, 126, 88, 35, 26, 10, 62, 106, 250, 230, -27, -13, _w_2h_flanged_mace(), None, None, [_w_billhook()],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands", "perk.mastery.mace", "perk.pathfinder"]),
        ("Axe2H", 90, 126, 86, 35, 25, 10, 60, 104, 245, 225, -26, -13, _w_greataxe(), None, None, [],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.underdog", "perk.pathfinder", "perk.rf_decisive"]),
        ("InitGreatsword", 88, 120, 90, 40, 28, 12, 62, 138, 118, 108, -9, -5, _w_greatsword(), None, None, [_w_battle_whip()],
         ["perk.dodge", "perk.relentless", "perk.nimble", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands", "perk.mastery.sword", "perk.rf_decisive"]),
        ("CleaverWhip", 86, 124, 88, 40, 26, 12, 60, 122, 118, 108, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip(), _t_net()],
         ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.killing_frenzy", "perk.mastery.cleaver", "perk.dodge", "perk.rf_second_wind"]),
        ("BillhookBack", 82, 118, 84, 42, 16, 12, 56, 112, 130, 115, -11, -6, _w_billhook(), None, None, [_t_net(), _w_battle_whip()],
         ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.berserk", "perk.killing_frenzy", "perk.pathfinder", "perk.rf_second_wind"]),
        ("BannerSgt", 86, 122, 74, 40, 16, 14, 102, 110, 150, 130, -13, -7, _w_banner(), None, None, [_w_battle_whip(), _t_net()],
         ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble", "perk.pathfinder"]),
        ("ThrowDuelist", 76, 116, 72, 88, 14, 16, 54, 120, 112, 102, -8, -4, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_noble_sword(), _t_net()],
         ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk", "perk.killing_frenzy"]),
        ("XbowHybrid", 74, 114, 64, 88, 12, 16, 54, 114, 112, 102, -8, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_heavy_jav(), _t_net()],
         ["perk.nimble", "perk.bullseye", "perk.quick_hands", "perk.mastery.crossbow", "perk.mastery.throwing", "perk.berserk"]),
        ("BowSniper", 72, 112, 56, 92, 12, 20, 54, 122, 108, 98, -8, -4, _w_warbow(), None, _ammo_arrows(), [_w_noble_sword(), _t_net()],
         ["perk.nimble", "perk.bullseye", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands", "perk.pathfinder"]),
    ]
    out = []
    for i, sp in enumerate(specs):
        nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks = sp
        out.append(
            _build_actor(
                i, "P", nm, "player", tiles[i],
                hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini,
                body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
                main=mh, off=oh, ammo=am, bag=bg, perks=pks,
                nimble_mult=0.48 if "perk.nimble" in pks else 1.0,
            )
        )
    return out


def build_living_b_earlymid_9(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Representative 9-man early/mid pure-living company (Day 18-35, low-to-mid 85-140 armor, Spearwall/Net/Banner/Thrower)."""
    specs = [
        ("EarlyTank1", 76, 110, 64, 35, 16, 8, 54, 104, 135, 115, -14, -6, _w_boar_spear(), _sh_heater(), None, [_t_net()],
         ["perk.rf_shield_sergeant", "perk.colossus", "perk.rotation"]),
        ("EarlyTank2", 74, 108, 62, 35, 15, 8, 52, 102, 125, 105, -13, -5, _w_militia_spear(), _sh_wooden(), None, [_t_net()],
         ["perk.colossus", "perk.fast_adaption", "perk.rotation"]),
        ("EarlyMace", 74, 108, 66, 35, 14, 6, 52, 106, 125, 105, -13, -5, _w_morning_star(), _sh_wooden(), None, [],
         ["perk.colossus", "perk.dodge", "perk.gifted"]),
        ("EarlyCleaver", 76, 112, 70, 38, 14, 8, 52, 114, 110, 95, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip(), _t_net()],
         ["perk.dodge", "perk.nimble", "perk.quick_hands", "perk.colossus", "perk.rf_second_wind"]),
        ("EarlyPole1", 70, 106, 70, 38, 10, 8, 50, 108, 100, 90, -9, -4, _w_billhook(), None, None, [_t_net()],
         ["perk.quick_hands", "perk.pathfinder", "perk.mastery.polearm"]),
        ("EarlyPole2", 68, 104, 68, 38, 10, 8, 50, 108, 95, 85, -8, -4, _w_pike(), None, None, [_t_net()],
         ["perk.quick_hands", "perk.pathfinder", "perk.rf_decisive"]),
        ("EarlyBanner", 74, 110, 66, 38, 10, 10, 78, 106, 105, 95, -10, -5, _w_banner(), None, None, [_w_battle_whip()],
         ["perk.rally_the_troops", "perk.fortified_mind", "perk.rotation", "perk.quick_hands"]),
        ("EarlyThrower", 66, 104, 58, 74, 8, 12, 48, 116, 85, 75, -7, -3, _w_javelin(), None, None, [_w_javelin(), _w_arming_sword(), _t_net()],
         ["perk.quick_hands", "perk.fast_adaption", "perk.mastery.throwing"]),
        ("EarlyXbow", 64, 102, 50, 74, 8, 12, 48, 112, 85, 75, -7, -3, _w_light_xbow(), None, _ammo_bolts(), [_w_arming_sword()],
         ["perk.bullseye", "perk.quick_hands", "perk.gifted"]),
    ]
    out = []
    for i, sp in enumerate(specs):
        nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks = sp
        out.append(
            _build_actor(
                i, "P", nm, "player", tiles[i],
                hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini,
                body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
                main=mh, off=oh, ammo=am, bag=bg, perks=pks,
                nimble_mult=0.58 if "perk.nimble" in pks else 1.0,
            )
        )
    return out


def _extract_split_enemy_pool(v3_snaps: Dict[str, dict], early_snaps: Dict[str, dict], seeds: Tuple[int, ...]) -> Dict[str, dict]:
    tags = tuple(f"_s{s}_" for s in seeds)
    pool: Dict[str, dict] = {}
    for src in (v3_snaps, early_snaps):
        for k, sn in sorted(src.items()):
            if k.startswith("mirror_") or not any(t in k for t in tags):
                continue
            for a in sn["actors"]:
                if a["side"] == "E":
                    cls = a["cls"]
                    if cls not in pool:
                        pool[cls] = copy.deepcopy(a)
    return pool


def _build_enemy_camp(camp: str, tiles: List[Tuple[int, int]], start_uid: int, epool: Dict[str, dict]) -> List[dict]:
    out: List[dict] = []

    def _add(cls_list: List[str]):
        for c in cls_list:
            if len(out) >= len(tiles):
                break
            proto = epool.get(c)
            if proto is None:
                proto = next((v for k, v in epool.items() if c.split("_")[0] in k), next(iter(epool.values())))
            out.append(_clone_enemy(proto, start_uid + len(out), tiles[len(out)]))

    # MidLate12 camps (calibrated for 45-70% Plan A baseline win rate!)
    if camp == "Noble_ML16":
        _add(["rf_footman_heavy"] * 5 + ["rf_billman_heavy"] * 4 + ["rf_arbalester_heavy"] * 4 + ["greatsword"] * 2 + ["knight"] * 1)
    elif camp == "Nomad_ML16":
        _add(["nomad_outlaw"] * 6 + ["nomad_archer"] * 4 + ["nomad_leader"] * 1 + ["executioner"] * 1 + ["desert_devil"] * 1)
    elif camp == "Necro_ML17":
        _add(["zombie_knight"] * 6 + ["rf_zombie_hero"] * 4 + ["zombie_yeoman"] * 3 + ["ghost"] * 2 + ["rf_banshee"] * 1 + ["necromancer"] * 1)
    elif camp == "Orc_ML14":
        _add(["orc_warrior"] * 5 + ["orc_berserker"] * 4 + ["orc_young"] * 3 + ["orc_warlord"] * 1)
    elif camp == "Orc_ML18_Heavy":
        _add(["orc_warrior"] * 8 + ["orc_berserker"] * 4 + ["orc_young"] * 5 + ["orc_warlord"] * 1)
    elif camp == "Southern_ML16":
        _add(["conscript"] * 5 + ["conscript_polearm"] * 3 + ["gunner"] * 3 + ["assassin"] * 2 + ["officer"] * 2)
    elif camp == "Beasts_ML_Unhold":
        for _ in range(3):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(1):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(6):
            out.append(_make_hyena(start_uid + len(out), tiles[len(out)], frenzied=True))
    # EarlyMid9 camps (calibrated for 45-70% Plan A baseline win rate!)
    elif camp == "Nomad_EM10":
        _add(["nomad_outlaw"] * 7 + ["nomad_cutthroat"] * 3 + ["nomad_archer"] * 3)
    elif camp == "Noble_EM9":
        _add(["footman"] * 3 + ["billman"] * 1 + ["arbalester"] * 2)
    elif camp == "Undead_EM12":
        _add(["zombie"] * 3 + ["zombie_yeoman"] * 4 + ["zombie_knight"] * 1 + ["necromancer"] * 1)
    elif camp == "Beasts_EM10":
        for _ in range(1):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(5):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=False))
        for _ in range(6):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
    else:
        raise ValueError(f"Unknown Living Track B camp: {camp}")
    return out


def _eval_one(args):
    k, sn, sd, g75 = args
    res = HeadlessBattle(sn, rng_seed=sd).run_battle(
        CrownJewelsAutopilotPolicy(g75), VanillaReforgedPolicy(), max_rounds=25
    )
    return k, sn["split"], sn["track_b_tier"], sn["camp"], res


def build_living_track_b() -> dict:
    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool_tr = _extract_split_enemy_pool(v3_raw, early_raw, TRAIN_SEEDS)
    epool_ho = _extract_split_enemy_pool(v3_raw, early_raw, HOLDOUT_SEEDS)

    schedule = [
        ("LivingB_MidLate12", build_living_b_midlate_12, 12, [
            ("Noble_ML16", "plains"),
            ("Nomad_ML16", "desert"),
            ("Necro_ML17", "hills"),
            ("Orc_ML14", "hills"),
            ("Southern_ML16", "desert"),
            ("Beasts_ML_Unhold", "snow"),
        ]),
        ("LivingB_EarlyMid9", build_living_b_earlymid_9, 9, [
            ("Nomad_EM10", "desert"),
            ("Noble_EM9", "plains"),
            ("Undead_EM12", "hills"),
            ("Beasts_EM10", "plains"),
        ]),
    ]

    snaps: Dict[str, dict] = {}
    for split_name, seeds, epool, seed_off in (
        ("holdout", HOLDOUT_SEEDS, epool_ho, 801000),
        ("train", TRAIN_SEEDS, epool_tr, 802000),
    ):
        for tier_lbl, roster_fn, p_cnt, camps in schedule:
            for camp_name, theme_pref in camps:
                for sd in seeds:
                    rng = random.Random(
                        int(hashlib.sha256(f"living_b:{split_name}:{tier_lbl}:{camp_name}:{sd}:{seed_off}".encode()).hexdigest()[:8], 16)
                    )
                    smap, tname = _gen_living_b_map(rng, theme_pref)
                    p_tiles = _pick_tiles(smap, "P", p_cnt, rng)
                    e_tiles = _pick_tiles(smap, "E", 20, rng)
                    p_actors = roster_fn(p_tiles)
                    e_actors = _build_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                    key = f"livingb_{tier_lbl}_{camp_name}_s{sd}_{tname}"
                    snaps[key] = {
                        "key": key,
                        "kind": "living_track_b",
                        "split": split_name,
                        "track_b_tier": tier_lbl,
                        "camp": camp_name,
                        "terrain": tname,
                        "seed": sd,
                        "oath": 0,
                        "corpsePool": 0,
                        "templates": {},
                        "map": smap,
                        "actors": p_actors + e_actors,
                    }

    # Strict zero-overlap MD5 assertion against ALL existing snapshot datasets in data/!
    prior_md5s = set()
    for pf in sorted(DATA_DIR.glob("snapshots_*.json")):
        if pf.resolve() == OUT_PATH.resolve():
            continue
        d = json.loads(pf.read_text("utf-8"))
        prior_md5s |= {_map_md5(s) for s in d.get("snapshots", {}).values()}
    new_md5s = {_map_md5(s) for s in snaps.values()}
    ov = new_md5s & prior_md5s
    assert len(ov) == 0, f"FATAL: Living Track B map MD5 overlap with prior datasets: {ov}"
    assert len(new_md5s) == len(snaps), f"Duplicate maps inside Living Track B: {len(new_md5s)} vs {len(snaps)}"

    return {
        "version": "living_track_b_v1_gen80",
        "retired_legacy_save": "Player 1 TEST 1.sav (kept strictly read-only, excluded from Gen 80 training/regular live tests)",
        "count": len(snaps),
        "train_count": sum(1 for v in snaps.values() if v["split"] == "train"),
        "holdout_count": sum(1 for v in snaps.values() if v["split"] == "holdout"),
        "unique_map_md5_count": len(new_md5s),
        "prior_overlap_md5_count": len(ov),
        "snapshots": snaps,
    }


def build_living_blind_gen80(
    out_path: pathlib.Path | None = None,
    seeds: Tuple[int, ...] = (17101, 17202),
) -> dict:
    """Build sealed zero-overlap Gen 80 Pure-Living Blind80 set (20 battles, unseen seeds 17101/17202).

    Uses enemy prototypes from sealed `snapshots_blind_gen80.json` first (with Holdout fallback for
    early-tier prototypes), generates fresh procedural maps with `seed_off=808000`, and asserts
    0 map-geometry MD5 overlap against EVERY existing `snapshots_*.json` dataset in `data/`.
    """
    target_out = out_path if out_path is not None else (DATA_DIR / "snapshots_blind_gen80_living.json")
    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, HOLDOUT_SEEDS)

    blind80_path = DATA_DIR / "snapshots_blind_gen80.json"
    if blind80_path.exists():
        b80_raw = json.loads(blind80_path.read_text("utf-8")).get("snapshots", {})
        for k, sn in sorted(b80_raw.items()):
            if k.startswith("mirror_"):
                continue
            for a in sn.get("actors", []):
                if a.get("side") == "E":
                    cls = a["cls"]
                    epool[cls] = copy.deepcopy(a)

    schedule = [
        ("LivingB_MidLate12", build_living_b_midlate_12, 12, [
            ("Noble_ML16", "plains"),
            ("Nomad_ML16", "desert"),
            ("Necro_ML17", "hills"),
            ("Orc_ML14", "hills"),
            ("Southern_ML16", "desert"),
            ("Beasts_ML_Unhold", "snow"),
        ]),
        ("LivingB_EarlyMid9", build_living_b_earlymid_9, 9, [
            ("Nomad_EM10", "desert"),
            ("Noble_EM9", "plains"),
            ("Undead_EM12", "hills"),
            ("Beasts_EM10", "plains"),
        ]),
    ]

    snaps: Dict[str, dict] = {}
    for tier_lbl, roster_fn, p_cnt, camps in schedule:
        for camp_name, theme_pref in camps:
            for sd in seeds:
                rng = random.Random(
                    int(hashlib.sha256(f"living_b_blind80:{tier_lbl}:{camp_name}:{sd}:808000".encode()).hexdigest()[:8], 16)
                )
                smap, tname = _gen_living_b_map(rng, theme_pref)
                p_tiles = _pick_tiles(smap, "P", p_cnt, rng)
                e_tiles = _pick_tiles(smap, "E", 20, rng)
                p_actors = roster_fn(p_tiles)
                e_actors = _build_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                key = f"blind80_living_{tier_lbl}_{camp_name}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": "living_blind80",
                    "split": "blind80",
                    "track_b_tier": tier_lbl,
                    "camp": camp_name,
                    "terrain": tname,
                    "seed": sd,
                    "oath": 0,
                    "corpsePool": 0,
                    "templates": {},
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    # Strict zero-overlap MD5 assertion against ALL existing snapshot datasets in data/!
    prior_md5s = set()
    prior_files = 0
    for pf in sorted(DATA_DIR.glob("snapshots_*.json")):
        if pf.resolve() == target_out.resolve():
            continue
        d = json.loads(pf.read_text("utf-8"))
        prior_md5s |= {_map_md5(s) for s in d.get("snapshots", {}).values()}
        prior_files += 1
    new_md5s = {_map_md5(s) for s in snaps.values()}
    ov = new_md5s & prior_md5s
    assert len(ov) == 0, f"FATAL: Living Blind80 map MD5 overlap with prior datasets: {ov}"
    assert len(new_md5s) == len(snaps), f"Duplicate maps inside Living Blind80: {len(new_md5s)} vs {len(snaps)}"

    return {
        "version": "living_blind_gen80_v1",
        "sealed_blind": True,
        "seeds": list(seeds),
        "count": len(snaps),
        "checked_prior_files": prior_files,
        "unique_map_md5_count": len(new_md5s),
        "prior_overlap_md5_count": len(ov),
        "snapshots": snaps,
    }


def build_living_b_peasant_16(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Gen 81 16-man Peasant Militia pure-living company (4 Tanks, 2 BF GS, 2 Flail/Mace, 2 Morale Gunner/Xbow, Banner, Polearms, Throwers)."""
    specs = [
        ("PeasTank1", 90, 124, 65, 32, 28, 12, 60, 98, 240, 220, -26, -13, _w_fighting_spear(), _sh_heater(), None, [_t_net()],
         ["perk.rf_shield_sergeant", "perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("PeasTank2", 88, 122, 64, 32, 26, 12, 58, 96, 235, 215, -25, -13, _w_boar_spear(), _sh_kite(), None, [_t_net()],
         ["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("PeasTank3", 86, 120, 64, 32, 26, 12, 58, 96, 230, 210, -25, -12, _w_fighting_spear(), _sh_heater(), None, [],
         ["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog"]),
        ("PeasTank4", 84, 118, 62, 32, 24, 12, 56, 94, 220, 200, -24, -12, _w_noble_sword(), _sh_kite(), None, [],
         ["perk.battle_forged", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("PeasBFGS1", 92, 128, 82, 35, 22, 10, 58, 106, 245, 225, -26, -13, _w_greatsword(), None, None, [],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.adrenaline", "perk.underdog", "perk.mastery.sword"]),
        ("PeasBFGS2", 90, 126, 80, 35, 22, 10, 58, 106, 240, 220, -26, -13, _w_greatsword(), None, None, [],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.adrenaline", "perk.underdog", "perk.mastery.sword"]),
        ("PeasHammer", 88, 124, 82, 35, 22, 10, 58, 102, 240, 220, -26, -13, _w_2h_hammer(), None, None, [],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.mastery.hammer", "perk.pathfinder"]),
        ("PeasMace", 88, 124, 82, 35, 22, 10, 58, 104, 235, 215, -25, -13, _w_2h_flanged_mace(), None, None, [_w_billhook()],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands", "perk.mastery.mace"]),
        ("PeasCleav", 84, 120, 82, 38, 22, 10, 56, 118, 115, 105, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip(), _t_net()],
         ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.killing_frenzy", "perk.mastery.cleaver"]),
        ("PeasBanner", 84, 120, 72, 38, 14, 12, 98, 108, 145, 125, -13, -7, _w_banner(), None, None, [_w_battle_whip(), _t_net()],
         ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble"]),
        ("PeasPole1", 80, 116, 80, 40, 14, 10, 54, 110, 125, 110, -11, -6, _w_billhook(), None, None, [_t_net()],
         ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.berserk", "perk.killing_frenzy"]),
        ("PeasPole2", 78, 114, 78, 40, 14, 10, 54, 110, 120, 105, -10, -5, _w_pike(), None, None, [_t_net()],
         ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.pathfinder"]),
        ("PeasGun1", 74, 114, 62, 82, 12, 14, 56, 114, 110, 100, -8, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_billhook(), _t_net()],
         ["perk.nimble", "perk.fearsome", "perk.overwhelm", "perk.quick_hands", "perk.mastery.crossbow"]),
        ("PeasGun2", 74, 114, 62, 82, 12, 14, 56, 114, 110, 100, -8, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_billhook(), _t_net()],
         ["perk.nimble", "perk.fearsome", "perk.overwhelm", "perk.quick_hands", "perk.mastery.crossbow"]),
        ("PeasThrow", 74, 114, 66, 84, 12, 14, 52, 118, 108, 98, -8, -4, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_noble_sword()],
         ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk"]),
        ("PeasBow", 70, 110, 54, 86, 10, 18, 52, 120, 104, 94, -8, -4, _w_warbow(), None, _ammo_arrows(), [_w_noble_sword()],
         ["perk.nimble", "perk.bullseye", "perk.berserk", "perk.killing_frenzy", "perk.pathfinder"]),
    ]
    return [
        _build_actor(
            i, "P", nm, "player", tiles[i],
            hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini,
            body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
            main=mh, off=oh, ammo=am, bag=bg, perks=pks,
            nimble_mult=0.50 if "perk.nimble" in pks else 1.0,
        )
        for i, (nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks) in enumerate(specs)
    ]


def build_living_b_glad_elite_12(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Gen 81 12-man Elite Gladiators pure-living company (High-INI/MDef duelists, 2H bruisers, Mace/Whip tempo)."""
    specs = [
        ("GladTank1", 98, 130, 74, 35, 36, 14, 68, 106, 260, 240, -28, -14, _w_fighting_spear(), _sh_heater(), None, [_t_net()],
         ["perk.rf_shield_sergeant", "perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("GladTank2", 96, 128, 72, 35, 34, 14, 66, 104, 255, 235, -28, -14, _w_noble_sword(), _sh_kite(), None, [_t_net()],
         ["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("GladAxe2H", 94, 128, 92, 35, 28, 10, 64, 110, 250, 230, -27, -13, _w_greataxe(), None, None, [],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.underdog", "perk.pathfinder", "perk.rf_decisive"]),
        ("GladHam2H", 94, 128, 92, 35, 28, 10, 64, 110, 250, 230, -27, -13, _w_2h_hammer(), None, None, [],
         ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.mastery.hammer", "perk.underdog"]),
        ("GladGS", 90, 124, 92, 38, 30, 12, 64, 138, 118, 108, -9, -5, _w_greatsword(), None, None, [_w_battle_whip()],
         ["perk.dodge", "perk.relentless", "perk.nimble", "perk.berserk", "perk.killing_frenzy", "perk.mastery.sword", "perk.rf_decisive"]),
        ("GladMaceD1", 88, 124, 92, 38, 30, 12, 62, 134, 118, 108, -9, -5, _w_morning_star(), None, None, [_t_net(), _w_noble_sword()],
         ["perk.nimble", "perk.dodge", "perk.relentless", "perk.duelist", "perk.quick_hands", "perk.mastery.mace", "perk.berserk", "perk.overwhelm"]),
        ("GladMaceD2", 88, 124, 90, 38, 28, 12, 62, 132, 118, 108, -9, -5, _w_morning_star(), None, None, [_t_net(), _w_noble_sword()],
         ["perk.nimble", "perk.dodge", "perk.relentless", "perk.duelist", "perk.quick_hands", "perk.mastery.mace", "perk.berserk", "perk.rf_second_wind"]),
        ("GladCleav1", 88, 126, 92, 40, 28, 12, 62, 126, 118, 108, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip(), _t_net()],
         ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.killing_frenzy", "perk.mastery.cleaver", "perk.dodge"]),
        ("GladCleav2", 86, 124, 90, 40, 28, 12, 62, 126, 118, 108, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip()],
         ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.killing_frenzy", "perk.mastery.cleaver", "perk.rf_second_wind"]),
        ("GladPole", 84, 120, 86, 42, 18, 12, 58, 116, 128, 114, -11, -6, _w_billhook(), None, None, [_t_net(), _w_battle_whip()],
         ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.berserk", "perk.killing_frenzy", "perk.pathfinder"]),
        ("GladBanner", 88, 122, 76, 40, 18, 14, 104, 114, 150, 130, -13, -7, _w_banner(), None, None, [_w_battle_whip(), _t_net()],
         ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble"]),
        ("GladThrow", 78, 118, 76, 90, 16, 16, 56, 124, 112, 102, -8, -4, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_noble_sword(), _t_net()],
         ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk", "perk.killing_frenzy"]),
    ]
    return [
        _build_actor(
            i, "P", nm, "player", tiles[i],
            hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini,
            body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
            main=mh, off=oh, ammo=am, bag=bg, perks=pks,
            nimble_mult=0.48 if "perk.nimble" in pks else 1.0,
        )
        for i, (nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks) in enumerate(specs)
    ]


def build_living_blind_gen81(
    out_path: pathlib.Path | None = None,
    seeds: Tuple[int, ...] = (18101, 18202),
) -> dict:
    """Build sealed zero-overlap Gen 81 Pure-Living + Beasts Blind81 set (20 battles, unseen seeds 18101/18202).
    Includes MidLate12, Peasant16 (vs 18-Orc/Necro), GladElite12 (vs Nomad/Southern), and EarlyMid9+Beasts!
    """
    target_out = out_path if out_path is not None else (DATA_DIR / "snapshots_blind_gen81_living.json")
    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, HOLDOUT_SEEDS)

    blind81_path = DATA_DIR / "snapshots_blind_gen81.json"
    if blind81_path.exists():
        b81_raw = json.loads(blind81_path.read_text("utf-8")).get("snapshots", {})
        for k, sn in sorted(b81_raw.items()):
            if k.startswith("mirror_"):
                continue
            for a in sn.get("actors", []):
                if a.get("side") == "E":
                    epool[a["cls"]] = copy.deepcopy(a)

    schedule = [
        ("LivingB_MidLate12", build_living_b_midlate_12, 12, [
            ("Noble_ML16", "plains"),
            ("Nomad_ML16", "desert"),
            ("Southern_ML16", "desert"),
            ("Beasts_ML_Unhold", "snow"),
        ]),
        ("LivingB_Peasant16", build_living_b_peasant_16, 16, [
            ("Orc_ML18_Heavy", "hills"),
            ("Necro_ML17", "plains"),
        ]),
        ("LivingB_GladElite12", build_living_b_glad_elite_12, 12, [
            ("Nomad_ML16", "desert"),
            ("Southern_ML16", "hills"),
        ]),
        ("LivingB_EarlyMid9", build_living_b_earlymid_9, 9, [
            ("Nomad_EM10", "desert"),
            ("Beasts_EM10", "plains"),
        ]),
    ]

    snaps: Dict[str, dict] = {}
    for tier_lbl, roster_fn, p_cnt, camps in schedule:
        for camp_name, theme_pref in camps:
            for sd in seeds:
                rng = random.Random(
                    int(hashlib.sha256(f"living_b_blind81:{tier_lbl}:{camp_name}:{sd}:818100".encode()).hexdigest()[:8], 16)
                )
                smap, tname = _gen_living_b_map(rng, theme_pref)
                p_tiles = _pick_tiles(smap, "P", p_cnt, rng)
                e_tiles = _pick_tiles(smap, "E", 20, rng)
                p_actors = roster_fn(p_tiles)
                e_actors = _build_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                key = f"blind81_living_{tier_lbl}_{camp_name}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": "living_blind81",
                    "split": "blind81",
                    "track_b_tier": tier_lbl,
                    "camp": camp_name,
                    "terrain": tname,
                    "seed": sd,
                    "oath": 0,
                    "corpsePool": 0,
                    "templates": {},
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    prior_md5s = set()
    prior_files = 0
    for pf in sorted(DATA_DIR.glob("snapshots_*.json")):
        if pf.resolve() == target_out.resolve():
            continue
        d = json.loads(pf.read_text("utf-8"))
        prior_md5s |= {_map_md5(s) for s in d.get("snapshots", {}).values()}
        prior_files += 1
    new_md5s = {_map_md5(s) for s in snaps.values()}
    ov = new_md5s & prior_md5s
    assert len(ov) == 0, f"FATAL: Living Blind81 map MD5 overlap with prior datasets: {ov}"
    assert len(new_md5s) == len(snaps), f"Duplicate maps inside Living Blind81: {len(new_md5s)} vs {len(snaps)}"

    return {
        "version": "living_blind_gen81_v1",
        "sealed_blind": True,
        "seeds": list(seeds),
        "count": len(snaps),
        "checked_prior_files": prior_files,
        "unique_map_md5_count": len(new_md5s),
        "prior_overlap_md5_count": len(ov),
        "snapshots": snaps,
    }


def build_living_blind_gen82(
    out_path: pathlib.Path | None = None,
    seeds: Tuple[int, ...] = (19101, 19202),
) -> dict:
    """Build sealed zero-overlap Gen 82 Pure-Living + Peasant16 + GladElite12 + Beasts Blind82 set (20 battles, unseen seeds 19101/19202)."""
    target_out = out_path if out_path is not None else (DATA_DIR / "snapshots_blind_gen82_living.json")
    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, HOLDOUT_SEEDS)

    for b_name in ("snapshots_blind_gen82.json", "snapshots_blind_gen81.json"):
        bp = DATA_DIR / b_name
        if bp.exists():
            b_raw = json.loads(bp.read_text("utf-8")).get("snapshots", {})
            for k, sn in sorted(b_raw.items()):
                if k.startswith("mirror_"):
                    continue
                for a in sn.get("actors", []):
                    if a.get("side") == "E":
                        epool[a["cls"]] = copy.deepcopy(a)
            break

    schedule = [
        ("LivingB_MidLate12", build_living_b_midlate_12, 12, [
            ("Noble_ML16", "plains"),
            ("Nomad_ML16", "desert"),
            ("Southern_ML16", "desert"),
            ("Beasts_ML_Unhold", "snow"),
        ]),
        ("LivingB_Peasant16", build_living_b_peasant_16, 16, [
            ("Orc_ML18_Heavy", "hills"),
            ("Necro_ML17", "plains"),
        ]),
        ("LivingB_GladElite12", build_living_b_glad_elite_12, 12, [
            ("Nomad_ML16", "desert"),
            ("Southern_ML16", "hills"),
        ]),
        ("LivingB_EarlyMid9", build_living_b_earlymid_9, 9, [
            ("Nomad_EM10", "desert"),
            ("Beasts_EM10", "plains"),
        ]),
    ]

    snaps: Dict[str, dict] = {}
    for tier_lbl, roster_fn, p_cnt, camps in schedule:
        for camp_name, theme_pref in camps:
            for sd in seeds:
                rng = random.Random(
                    int(hashlib.sha256(f"living_b_blind82:{tier_lbl}:{camp_name}:{sd}:828200".encode()).hexdigest()[:8], 16)
                )
                smap, tname = _gen_living_b_map(rng, theme_pref)
                p_tiles = _pick_tiles(smap, "P", p_cnt, rng)
                e_tiles = _pick_tiles(smap, "E", 20, rng)
                p_actors = roster_fn(p_tiles)
                e_actors = _build_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                key = f"blind82_living_{tier_lbl}_{camp_name}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": "living_blind82",
                    "split": "blind82",
                    "track_b_tier": tier_lbl,
                    "camp": camp_name,
                    "terrain": tname,
                    "seed": sd,
                    "oath": 0,
                    "corpsePool": 0,
                    "templates": {},
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    prior_md5s = set()
    prior_files = 0
    for pf in sorted(DATA_DIR.glob("snapshots_*.json")):
        if pf.resolve() == target_out.resolve():
            continue
        d = json.loads(pf.read_text("utf-8"))
        prior_md5s |= {_map_md5(s) for s in d.get("snapshots", {}).values()}
        prior_files += 1
    new_md5s = {_map_md5(s) for s in snaps.values()}
    ov = new_md5s & prior_md5s
    assert len(ov) == 0, f"FATAL: Living Blind82 map MD5 overlap with prior datasets: {ov}"
    assert len(new_md5s) == len(snaps), f"Duplicate maps inside Living Blind82: {len(new_md5s)} vs {len(snaps)}"

    return {
        "version": "living_blind_gen82_v1",
        "sealed_blind": True,
        "seeds": list(seeds),
        "count": len(snaps),
        "checked_prior_files": prior_files,
        "unique_map_md5_count": len(new_md5s),
        "prior_overlap_md5_count": len(ov),
        "snapshots": snaps,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--blind-gen80", action="store_true", help="Generate sealed zero-overlap Pure-Living Blind80 set (20 battles, no peeking)")
    ap.add_argument("--blind-gen81", action="store_true", help="Generate sealed zero-overlap Pure-Living+Peasant16+GladElite12+Beasts Blind81 set (20 battles, no peeking)")
    ap.add_argument("--blind-gen82", action="store_true", help="Generate sealed zero-overlap Pure-Living+Peasant16+GladElite12+Beasts Blind82 set (20 battles, no peeking)")
    args = ap.parse_args()

    if args.blind_gen82:
        out_p = DATA_DIR / "snapshots_blind_gen82_living.json"
        bundle = build_living_blind_gen82(out_path=out_p)
        out_p.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
        print(
            f"Generated {bundle['count']} SEALED LIVING BLIND82 snapshots "
            f"(checked_prior_files={bundle['checked_prior_files']}, "
            f"unique_maps={bundle['unique_map_md5_count']}, "
            f"prior_overlap={bundle['prior_overlap_md5_count']}) -> {out_p}",
            flush=True,
        )
        return

    if args.blind_gen81:
        out_p = DATA_DIR / "snapshots_blind_gen81_living.json"
        bundle = build_living_blind_gen81(out_path=out_p)
        out_p.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
        print(
            f"Generated {bundle['count']} SEALED LIVING BLIND81 snapshots "
            f"(checked_prior_files={bundle['checked_prior_files']}, "
            f"unique_maps={bundle['unique_map_md5_count']}, "
            f"prior_overlap={bundle['prior_overlap_md5_count']}) -> {out_p}",
            flush=True,
        )
        return

    if args.blind_gen80:
        out_p = DATA_DIR / "snapshots_blind_gen80_living.json"
        bundle = build_living_blind_gen80(out_path=out_p)
        out_p.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
        print(
            f"Generated {bundle['count']} SEALED LIVING BLIND80 snapshots "
            f"(checked_prior_files={bundle['checked_prior_files']}, "
            f"unique_maps={bundle['unique_map_md5_count']}, "
            f"prior_overlap={bundle['prior_overlap_md5_count']}) -> {out_p}",
            flush=True,
        )
        return

    bundle = build_living_track_b()
    OUT_PATH.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    snaps = bundle["snapshots"]
    print(
        f"Generated {bundle['count']} Living Track B snapshots (train={bundle['train_count']}, "
        f"holdout={bundle['holdout_count']}, unique_maps={bundle['unique_map_md5_count']}, "
        f"prior_overlap={bundle['prior_overlap_md5_count']}) -> {OUT_PATH}",
        flush=True,
    )

    g75 = load_gen75_anchor()
    jobs = [
        (k, sn, (int(hashlib.md5(f"planb:{k}".encode()).hexdigest()[:8], 16) % 900000) + 1000, g75)
        for k, sn in sorted(snaps.items())
    ]
    by_split = defaultdict(list)
    by_tier = defaultdict(list)
    by_camp = defaultdict(list)
    with concurrent.futures.ProcessPoolExecutor(max_workers=16) as ex:
        for k, sp, tr, cp, res in ex.map(_eval_one, jobs):
            by_split[sp].append(res)
            by_tier[(sp, tr)].append(res)
            by_camp[(tr, cp)].append(res)

    print("\n=== Plan A Gen 75 Baseline Calibration Audit (Target WR: 45%-70%) ===")
    for sp in ("train", "holdout"):
        st = summarize_results(by_split[sp])
        sc = undead_gate_score(st)
        print(f"  SPLIT {sp:<8} (n={len(by_split[sp]):2d}): Win={st['win_rate']*100:5.1f}% | Score={sc:6.2f} | CD={st['core_dead']:.2f} | Vit={st['p_vital_frac']*100:4.1f}%")
    for (sp, tr), rows in sorted(by_tier.items()):
        st = summarize_results(rows)
        print(f"    {sp:<7} {tr:<18} (n={len(rows):2d}): Win={st['win_rate']*100:5.1f}% | CD={st['core_dead']:.2f}")
    print("\n  Per-Camp Breakdown (Train+Holdout combined, n=10 each):")
    for (tr, cp), rows in sorted(by_camp.items()):
        st = summarize_results(rows)
        print(f"    {tr:<18} {cp:<18}: Win={st['win_rate']*100:5.1f}% | CD={st['core_dead']:.2f}")


if __name__ == "__main__":
    main()
