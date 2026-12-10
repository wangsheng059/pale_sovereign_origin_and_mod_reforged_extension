#!/usr/bin/env python3
"""Gen 86 Cross-Origin PvE Dataset & Benchmark Builder.

Key Gen 86 data-hygiene & distribution upgrades over Gen 85 (strictly read-only on all prior sets):
  1. True Single-Counted Reforged 0.9.3 Armor & Steady Initial Morale:
     - Every synthetic human unit strictly enforces `baseProps.bodyArm = 0`, `baseProps.headArm = 0`,
       and `morale = 3 (Steady)`, `maxMorale = 4 (Confident)`, routing 100% of equipped armor through
       `items.body.cond / items.head.cond` (eliminating Gen 85's 2x human armor inflation!).
     - Mandatory `print_stat_health_table` audits min/median/mean/max effective armor, HP, MAtk, MDef,
       Resolve, and Morale per origin & tier and asserts zero synthetic double-armor violations.
  2. 15%-20% Authentic Early-Game Day 1-25 Low-Armor / Low-Level Distribution:
     - 6-9 brothers (`52-72 HP`, `52-65 MAtk`, `3-15 MDef`, `30-115` leather/padded/chainmail armor,
       militia spears, wooden shields, clubs, pitchforks, light xbows, nets) across all 6 origins,
       preventing early-game `nn_v = -0.87` OOD value collapse.
  3. 35%-40% Mid/Late High-Pressure Camp Weight across the 5 Lethal Camp Archetypes:
     - Barbarian Chosen + Armored Unhold (`barbarian_champion` + `unhold_frost_armored`)
     - Goblin City (`goblin_shaman` + `goblin_leader` Overseer + `goblin_ambusher` + `goblin_fighter`)
     - Southern Gunners + Mortar + Assassins (`gunner` + `mortar` + `engineer` + `assassin` + `officer`)
     - 18-22 Heavy Orc Sea (`orc_warlord` + `orc_berserker` + `orc_warrior` + `orc_young`)
     - Ancient High Priest + Ghosts/Banshees + Elite Legion (`skeleton_priest` + `ghost`/`rf_banshee` + Honor Guard)
  4. Strict Blind Isolation:
     - `--split train_dev` builds ONLY `snapshots_train_gen86.json` (480 maps) and `snapshots_dev_gen86.json` (96 maps).
     - `--split blind300` builds `snapshots_blind_cross_origin_gen86.json` (300 maps) STRICTLY in Stage 4 AFTER weights & gates freeze!
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import pathlib
import random
import statistics
import sys
from collections import Counter, defaultdict
from typing import Dict, List, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.build_cross_origin_gen83 import (
    ALL_SIX_ORIGINS,
    _adjust_built_actor,
    _extract_pale_player_templates,
    _w_qatal,
    build_davkul_roster,
    build_gladiators_roster,
    build_lone_wolf_roster,
    build_mercenaries_roster,
    build_peasant_roster,
    place_pale_roster,
)
from tools.headless_bb.build_cross_origin_gen84 import (
    _load_prior_md5s,
    build_gen84_enemy_camp,
)
from tools.headless_bb.build_cross_origin_gen85 import (
    _build_gladiators_roster_g85,
    _ensure_pale_bannerman,
    _has_player_banner,
)
from tools.headless_bb.build_living_track_b import (
    HOLDOUT_SEEDS,
    TRAIN_SEEDS,
    _extract_split_enemy_pool,
    _gen_living_b_map,
    _map_md5,
    _pick_tiles,
)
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
    _w_arming_sword,
    _w_banner,
    _w_battle_whip,
    _w_billhook,
    _w_boar_spear,
    _w_fighting_spear,
    _w_greatsword,
    _w_heavy_jav,
    _w_javelin,
    _w_light_xbow,
    _w_military_cleaver,
    _w_militia_spear,
    _w_morning_star,
    _w_pike,
    _w_pitchfork,
    _w_shortbow,
)

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


# ======================================================================================
# Authentic Day 1-25 Early-Game Low-Armor / Low-Level Squads (6-9 Bros, 30-115 Armor)
# ======================================================================================

def _build_early_day1_25_roster(origin: str, tiles: List[Tuple[int, int]], pale_tmpls: Dict[str, dict]) -> Tuple[List[dict], dict, int]:
    """Build genuine Day 1-25 low-armor (30-115), low-level (Lv 1-5) company rosters for each origin."""
    if origin == "PaleSovereign":
        # Real early PaleSovereign template already has authentic Day 1-20 low armor (~50-115).
        p_actors, templates, oath = place_pale_roster(pale_tmpls["early"], tiles, scale_mid=False)
        for a in p_actors:
            if "undead" not in a.get("flags", []):
                a["morale"] = 3
                a["maxMorale"] = 4
        return p_actors, templates, oath

    if origin == "Mercenaries":
        # 8-man Day 10-20 mercenary company (armor 45-110, HP 56-70, MAtk 54-64)
        specs = [
            ("EarlySpear1", 66, 98, 58, 32, 11, 5, 46, 102, 95, 80, -10, -4, _w_boar_spear(), _sh_wooden(), None, [_t_net()], ["perk.colossus", "perk.fast_adaption"]),
            ("EarlySpear2", 64, 96, 56, 32, 10, 5, 44, 100, 80, 70, -8, -4, _w_militia_spear(), _sh_wooden(), None, [], ["perk.colossus"]),
            ("EarlyMace", 68, 100, 62, 32, 9, 4, 48, 104, 105, 85, -11, -5, _w_morning_star(), _sh_wooden(), None, [], ["perk.gifted", "perk.colossus"]),
            ("EarlySword", 64, 98, 60, 32, 10, 5, 46, 108, 85, 75, -8, -4, _w_arming_sword(), _sh_wooden(), None, [_t_net()], ["perk.dodge"]),
            ("EarlyPole", 60, 95, 62, 35, 5, 5, 44, 104, 65, 55, -6, -3, _w_pitchfork(), None, None, [_t_net()], ["perk.fast_adaption"]),
            ("EarlyBanner", 64, 98, 58, 34, 6, 6, 66, 102, 75, 65, -7, -3, _w_banner(), None, None, [], ["perk.rally_the_troops", "perk.fortified_mind"]),
            ("EarlyThrow", 56, 94, 52, 62, 4, 8, 42, 110, 50, 45, -4, -2, _w_javelin(), None, None, [_w_javelin(), _w_arming_sword()], ["perk.quick_hands"]),
            ("EarlyXbow", 54, 92, 46, 64, 4, 9, 42, 106, 45, 40, -4, -2, _w_light_xbow(), None, _ammo_bolts(), [_w_arming_sword()], ["perk.fast_adaption"]),
        ]
    elif origin == "PeasantMilitia":
        # 9-man Day 5-18 low-tier militia (armor 30-95, HP 54-68, MAtk 52-58)
        specs = [
            ("MilitiaSp1", 62, 98, 54, 30, 9, 4, 42, 100, 80, 65, -8, -3, _w_militia_spear(), _sh_wooden(), None, [_t_net()], ["perk.fast_adaption"]),
            ("MilitiaSp2", 62, 96, 54, 30, 9, 4, 42, 98, 75, 60, -7, -3, _w_militia_spear(), _sh_wooden(), None, [], ["perk.fast_adaption"]),
            ("MilitiaSp3", 60, 96, 53, 30, 8, 4, 40, 98, 65, 55, -6, -3, _w_militia_spear(), _sh_wooden(), None, [], ["perk.colossus"]),
            ("MilitiaSp4", 60, 96, 53, 30, 8, 4, 40, 98, 65, 55, -6, -3, _w_boar_spear(), _sh_wooden(), None, [], ["perk.colossus"]),
            ("MilitiaClub", 64, 98, 56, 30, 7, 4, 44, 102, 85, 70, -8, -4, _w_morning_star(), _sh_wooden(), None, [], ["perk.gifted"]),
            ("MilitiaFork1", 56, 94, 56, 32, 4, 5, 40, 104, 45, 35, -4, -2, _w_pitchfork(), None, None, [], ["perk.fast_adaption"]),
            ("MilitiaFork2", 56, 94, 56, 32, 4, 5, 40, 104, 45, 35, -4, -2, _w_pitchfork(), None, None, [_t_net()], ["perk.fast_adaption"]),
            ("MilitiaBan", 60, 96, 54, 32, 5, 6, 62, 102, 65, 55, -6, -3, _w_banner(), None, None, [], ["perk.rally_the_troops"]),
            ("MilitiaBow", 54, 92, 44, 60, 4, 8, 40, 108, 35, 30, -3, -2, _w_shortbow(), None, _ammo_arrows(), [_w_arming_sword()], ["perk.fast_adaption"]),
        ]
    elif origin == "Gladiators":
        # 6-man Day 5-15 Gladiators (3 signature arena fighters + 3 cheap low-armor hires)
        specs = [
            ("GladBearE", 74, 110, 66, 32, 15, 7, 56, 104, 115, 105, -12, -5, _w_morning_star(), _sh_heater(), None, [_t_net()], ["perk.colossus", "perk.underdog"]),
            ("GladLionE", 70, 108, 70, 35, 14, 7, 54, 118, 95, 85, -8, -4, _w_arming_sword(), _sh_wooden(), None, [_w_battle_whip()], ["perk.dodge", "perk.fast_adaption"]),
            ("GladViperE", 68, 108, 70, 35, 15, 8, 52, 124, 90, 80, -7, -4, _w_qatal(), None, None, [_t_net(), _w_arming_sword()], ["perk.dodge", "perk.quick_hands"]),
            ("ArenaHire1", 60, 96, 55, 32, 8, 4, 44, 102, 65, 55, -6, -3, _w_militia_spear(), _sh_wooden(), None, [], ["perk.fast_adaption"]),
            ("ArenaHire2", 58, 94, 58, 34, 5, 5, 56, 104, 60, 50, -5, -3, _w_banner(), None, None, [], ["perk.rally_the_troops"]),
            ("ArenaThrowE", 56, 94, 50, 64, 5, 8, 44, 112, 45, 40, -4, -2, _w_javelin(), None, None, [_w_javelin(), _w_arming_sword()], ["perk.quick_hands"]),
        ]
    elif origin == "LoneWolf":
        # 6-man Day 10-20 Lone Wolf (1 strong early knight in ~115-150 armor + 5 low-armor squires)
        specs = [
            ("LoneKnightE", 84, 118, 76, 35, 18, 8, 64, 104, 150, 135, -16, -8, _w_greatsword(), None, None, [_w_pitchfork()], ["perk.colossus", "perk.underdog", "perk.pathfinder"]),
            ("SquireSp1", 64, 98, 56, 32, 10, 4, 46, 102, 90, 75, -9, -4, _w_boar_spear(), _sh_wooden(), None, [_t_net()], ["perk.colossus"]),
            ("SquireSp2", 62, 96, 55, 32, 9, 4, 44, 100, 75, 65, -7, -3, _w_militia_spear(), _sh_wooden(), None, [], ["perk.fast_adaption"]),
            ("SquirePoleE", 58, 94, 60, 34, 5, 5, 44, 104, 55, 45, -5, -2, _w_pitchfork(), None, None, [_t_net()], ["perk.fast_adaption"]),
            ("SquireBanE", 62, 96, 56, 34, 6, 6, 64, 102, 65, 55, -6, -3, _w_banner(), None, None, [], ["perk.rally_the_troops"]),
            ("SquireXbowE", 54, 92, 46, 64, 4, 8, 42, 108, 45, 35, -4, -2, _w_light_xbow(), None, _ammo_bolts(), [_w_arming_sword()], ["perk.fast_adaption"]),
        ]
    else:  # DavkulCultists
        # 8-man Day 8-20 low-armor high-resolve cultists (armor 40-100, brav 62-78)
        specs = [
            ("CultSp1", 68, 102, 56, 30, 10, 5, 64, 102, 90, 75, -9, -4, _w_boar_spear(), _sh_wooden(), None, [_t_net()], ["perk.colossus", "perk.fortified_mind"]),
            ("CultSp2", 66, 100, 55, 30, 9, 5, 62, 100, 80, 65, -8, -4, _w_militia_spear(), _sh_wooden(), None, [], ["perk.colossus", "perk.nine_lives"]),
            ("CultMace", 70, 102, 60, 30, 8, 4, 64, 104, 95, 80, -10, -4, _w_morning_star(), _sh_wooden(), None, [], ["perk.fearsome", "perk.colossus"]),
            ("CultCleav", 66, 102, 62, 32, 8, 5, 64, 106, 80, 70, -8, -4, _w_military_cleaver(), None, None, [_t_net()], ["perk.dodge", "perk.nine_lives"]),
            ("CultFork", 60, 96, 58, 34, 5, 5, 62, 104, 55, 45, -5, -2, _w_pitchfork(), None, None, [], ["perk.fast_adaption"]),
            ("CultBan", 66, 100, 58, 34, 6, 6, 78, 104, 70, 60, -7, -3, _w_banner(), None, None, [], ["perk.rally_the_troops", "perk.fortified_mind"]),
            ("CultJav", 58, 96, 50, 62, 5, 8, 60, 110, 45, 40, -4, -2, _w_javelin(), None, None, [_w_javelin(), _w_arming_sword()], ["perk.quick_hands"]),
            ("CultXbow", 56, 94, 46, 62, 4, 8, 60, 106, 40, 35, -3, -2, _w_light_xbow(), None, _ammo_bolts(), [_w_arming_sword()], ["perk.fast_adaption"]),
        ]

    actors = [
        _build_actor(
            i, "P", nm, "player", tiles[i],
            hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini,
            body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
            main=mh, off=oh, ammo=am, bag=bg, perks=pks,
            nimble_mult=1.0, morale=3,
        )
        for i, (nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks) in enumerate(specs)
    ]
    return actors, {}, 0


def _sanitize_human_armor_and_morale(actors: List[dict]) -> None:
    """Enforce zero double-armor and Steady (3) initial morale on every living human unit."""
    for a in actors:
        if a.get("side") != "P":
            continue
        fl = a.get("flags", [])
        if "undead" in fl:
            continue
        # Living human player brother: armor MUST live strictly in items.body/head
        its = a.get("items", {})
        bp = a.get("baseProps", {})
        if isinstance(its, dict) and isinstance(bp, dict):
            if its.get("body") is not None:
                bp["bodyArm"] = 0
                bp["bodyArmMax"] = 0
            if its.get("head") is not None:
                bp["headArm"] = 0
                bp["headArmMax"] = 0
        if int(a.get("morale", 3)) < 3:
            a["morale"] = 3
            a["maxMorale"] = max(4, int(a.get("maxMorale", 4)))


def _build_player_side_g86(
    origin: str,
    tier: str,
    p_tiles: List[Tuple[int, int]],
    pale_tmpls: Dict[str, dict],
    ti: int,
    oi: int,
    use_transfer: bool = False,
) -> Tuple[List[dict], dict, int, int]:
    if tier == "early":
        p_actors, templates, oath = _build_early_day1_25_roster(origin, p_tiles, pale_tmpls)
        _sanitize_human_armor_and_morale(p_actors)
        return p_actors, templates, oath, 0

    templates = {}
    oath = 0
    corpse_pool = 0
    if origin == "Mercenaries":
        p_actors = build_mercenaries_roster(tier, p_tiles, transfer=use_transfer)
    elif origin == "PeasantMilitia":
        p_actors = build_peasant_roster(tier, p_tiles, transfer=use_transfer)
    elif origin == "Gladiators":
        p_actors = _build_gladiators_roster_g85(tier, p_tiles, transfer=use_transfer)
    elif origin == "LoneWolf":
        p_actors = build_lone_wolf_roster(tier, p_tiles, transfer=use_transfer)
    elif origin == "DavkulCultists":
        p_actors = build_davkul_roster(tier, p_tiles, transfer=use_transfer)
    else:
        use_scourge = (ti % 2 == 1)
        src_p = pale_tmpls["scourge" if use_scourge else "champ"]
        p_actors, templates, oath = place_pale_roster(src_p, p_tiles, scale_mid=(tier == "mid"))
        p_actors = _ensure_pale_bannerman(p_actors, tier, p_tiles)
        corpse_pool = (0, 2, 6, 11, 14)[(ti + oi) % 5] if use_scourge else 0

    _sanitize_human_armor_and_morale(p_actors)
    if tier in ("mid", "late"):
        assert _has_player_banner(p_actors), f"Gen 86 bannerman invariant failed for {origin}/{tier}"
    return p_actors, templates, oath, corpse_pool


# ======================================================================================
# Gen 86 Enemy Camp Library (Early Day 1-25 + 5 Lethal High-Pressure Camps + Standard)
# ======================================================================================

def build_gen86_enemy_camp(
    camp: str,
    tiles: List[Tuple[int, int]],
    start_uid: int,
    epool: Dict[str, dict],
) -> Tuple[List[dict], str]:
    """Return `(enemy_actors, enemy_family)` covering Day 1-25 early camps and 5 lethal high-pressure camps."""
    out: List[dict] = []

    def _add(cls_list: List[str]):
        for c in cls_list:
            if len(out) >= len(tiles):
                break
            proto = epool.get(c)
            if proto is None:
                proto = next((v for k, v in epool.items() if c.split("_")[0] in k), next(iter(epool.values())))
            out.append(_clone_enemy(proto, start_uid + len(out), tiles[len(out)]))

    # --- Early Day 1-25 Camps (balanced for 6-9 low-armor bros -> ~55-65% Plan A win rate) ---
    if camp == "Early_ThrallBand7":
        _add(["barbarian_thrall"] * 5 + ["barbarian_marauder"] * 2)
        return out, "Orcs"
    if camp == "Early_ThrallBand9":
        _add(["barbarian_thrall"] * 6 + ["barbarian_marauder"] * 3)
        return out, "Orcs"
    if camp == "Early_NomadBand7":
        _add(["nomad_cutthroat"] * 4 + ["nomad_outlaw"] * 2 + ["nomad_slinger"] * 1)
        return out, "Nomads"
    if camp == "Early_NomadBand9":
        _add(["nomad_cutthroat"] * 5 + ["nomad_outlaw"] * 2 + ["nomad_slinger"] * 2)
        return out, "Nomads"
    if camp == "Early_ZombieBand8":
        _add(["zombie"] * 5 + ["zombie_yeoman"] * 4 + ["zombie_knight"] * 1)
        return out, "Undead"
    if camp == "Early_SkelBand7":
        _add(["skeleton_light"] * 5 + ["skeleton_medium"] * 3 + ["skeleton_medium_polearm"] * 1)
        return out, "Undead"
    if camp == "Early_BeastPack7":
        for _ in range(3):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=False))
        for _ in range(4):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
        return out, "Beasts"
    if camp == "Early_GoblinRaid7":
        _add(["goblin_fighter"] * 4 + ["goblin_ambusher"] * 4 + ["goblin_wolfrider"] * 2)
        return out, "Goblins"
    if camp == "Early_SouthernPatrol7":
        _add(["conscript"] * 5 + ["conscript_polearm"] * 3 + ["gunner"] * 1)
        return out, "Southern"

    # --- 5 Lethal Mid/Late High-Pressure Camps (35%-40% of Mid/Late pool) ---
    # 1. Barbarian Chosen + Armored Unhold
    if camp == "Lethal_BarbChosenUnhold_M":
        _add(["barbarian_champion"] * 3 + ["barbarian_marauder"] * 5 + ["barbarian_drummer"] * 1 + ["unhold_frost_armored"] * 1)
        return out, "Orcs"
    if camp == "Lethal_BarbChosenUnhold_L":
        _add(["barbarian_champion"] * 5 + ["barbarian_marauder"] * 4 + ["barbarian_drummer"] * 1 + ["barbarian_beastmaster"] * 1 + ["unhold_frost_armored"] * 2)
        return out, "Orcs"
    if camp == "Lethal_BarbChosenUnhold_PeasL":
        _add(["barbarian_champion"] * 6 + ["barbarian_marauder"] * 5 + ["barbarian_drummer"] * 1 + ["barbarian_beastmaster"] * 1 + ["unhold_frost_armored"] * 2)
        return out, "Orcs"

    # 2. Goblin City (Shaman + Overseer + Ambushers + Wolfriders, authentic 18-24 goblin density)
    if camp == "Lethal_GoblinCity_M":
        _add(["goblin_fighter"] * 6 + ["goblin_ambusher"] * 6 + ["goblin_wolfrider"] * 3 + ["goblin_leader"] * 2 + ["goblin_shaman"] * 2)
        return out, "Goblins"
    if camp == "Lethal_GoblinCity_L":
        _add(["goblin_fighter"] * 7 + ["goblin_ambusher"] * 8 + ["goblin_wolfrider"] * 4 + ["goblin_leader"] * 2 + ["goblin_shaman"] * 3)
        return out, "Goblins"
    if camp == "Lethal_GoblinCity_PeasL":
        _add(["goblin_fighter"] * 7 + ["goblin_ambusher"] * 8 + ["goblin_wolfrider"] * 4 + ["goblin_leader"] * 2 + ["goblin_shaman"] * 3)
        return out, "Goblins"

    # 3. Southern Gunners + Mortar + Assassins
    if camp == "Lethal_SouthMortarGun_M":
        _add(["conscript"] * 6 + ["conscript_polearm"] * 2 + ["gunner"] * 4 + ["assassin"] * 3 + ["officer"] * 1 + ["engineer"] * 1 + ["mortar"] * 1)
        return out, "Southern"
    if camp == "Lethal_SouthMortarGun_L":
        _add(["conscript"] * 6 + ["conscript_polearm"] * 3 + ["gunner"] * 4 + ["assassin"] * 3 + ["officer"] * 2 + ["engineer"] * 1 + ["mortar"] * 1)
        return out, "Southern"
    if camp == "Lethal_SouthMortarGun_PeasL":
        _add(["conscript"] * 7 + ["conscript_polearm"] * 3 + ["gunner"] * 4 + ["assassin"] * 3 + ["officer"] * 2 + ["engineer"] * 1 + ["mortar"] * 1)
        return out, "Southern"

    # 4. 16-22 Heavy Orc Sea
    if camp == "Lethal_OrcSea_M":
        _add(["orc_warrior"] * 5 + ["orc_berserker"] * 3 + ["orc_young"] * 5 + ["orc_warlord"] * 1)
        return out, "Orcs"
    if camp == "Lethal_OrcSea_L":
        _add(["orc_warrior"] * 7 + ["orc_berserker"] * 4 + ["orc_young"] * 6 + ["orc_warlord"] * 1)
        return out, "Orcs"
    if camp == "Lethal_OrcSea_PeasL":
        _add(["orc_warrior"] * 9 + ["orc_berserker"] * 5 + ["orc_young"] * 6 + ["orc_warlord"] * 1)
        return out, "Orcs"

    # 5. Ancient High Priest + Ghosts + Elite Legion
    if camp == "Lethal_AncientPriestGhost_M":
        _add(["rf_skeleton_medium_elite"] * 4 + ["rf_skeleton_medium_elite_polearm"] * 3 + ["rf_skeleton_heavy_elite"] * 5 + ["rf_skeleton_decanus"] * 1 + ["ghost"] * 1 + ["skeleton_priest"] * 2)
        return out, "Undead"
    if camp == "Lethal_AncientPriestGhost_L":
        _add(["rf_skeleton_medium_elite"] * 4 + ["rf_skeleton_medium_elite_polearm"] * 4 + ["rf_skeleton_heavy_elite"] * 6 + ["rf_skeleton_legatus"] * 1 + ["ghost"] * 2 + ["skeleton_priest"] * 2)
        return out, "Undead"
    if camp == "Lethal_AncientPriestGhost_PeasL":
        _add(["rf_skeleton_medium_elite"] * 5 + ["rf_skeleton_medium_elite_polearm"] * 4 + ["rf_skeleton_heavy_elite"] * 6 + ["rf_skeleton_legatus"] * 1 + ["ghost"] * 2 + ["skeleton_priest"] * 2)
        return out, "Undead"

    # --- Calibrated Standard Mid/Late Camps (Single-Counted True Armor Balance) ---
    if camp == "G86_Beasts_M11":
        for _ in range(2):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(4):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=True))
        for _ in range(4):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
        return out, "Beasts"
    if camp == "G86_Beasts_L14":
        for _ in range(3):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(2):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(5):
            out.append(_make_hyena(start_uid + len(out), tiles[len(out)], frenzied=True))
        for _ in range(4):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
        return out, "Beasts"
    if camp == "G86_Nomad_M13":
        _add(["nomad_outlaw"] * 6 + ["nomad_archer"] * 3 + ["nomad_leader"] * 1 + ["executioner"] * 1 + ["desert_devil"] * 1 + ["desert_stalker"] * 1)
        return out, "Nomads"
    if camp == "G86_Nomad_L16":
        _add(["nomad_outlaw"] * 6 + ["nomad_archer"] * 4 + ["nomad_leader"] * 2 + ["executioner"] * 2 + ["desert_devil"] * 1 + ["desert_stalker"] * 1)
        return out, "Nomads"
    if camp == "G86_Noble_M12":
        _add(["noble_footman"] * 3 + ["rf_footman_heavy"] * 3 + ["noble_billman"] * 3 + ["noble_arbalester"] * 3 + ["noble_greatsword"] * 2 + ["knight"] * 1 + ["rf_squire"] * 1)
        return out, "Nobles"
    if camp == "G86_Noble_L16":
        _add(["rf_footman_heavy"] * 5 + ["rf_billman_heavy"] * 4 + ["rf_arbalester_heavy"] * 4 + ["noble_greatsword"] * 2 + ["knight"] * 3 + ["rf_marshal"] * 1)
        return out, "Nobles"
    if camp == "G86_Necro_M14":
        _add(["zombie_knight"] * 5 + ["rf_zombie_hero"] * 3 + ["zombie_yeoman"] * 4 + ["ghost"] * 2 + ["necromancer"] * 1)
        return out, "Undead"
    if camp == "G86_Necro_L17":
        _add(["zombie_knight"] * 6 + ["rf_zombie_hero"] * 7 + ["zombie_yeoman"] * 3 + ["ghost"] * 1 + ["necromancer"] * 1)
        return out, "Undead"
    if camp == "G86_Southern_M15":
        _add(["conscript"] * 5 + ["conscript_polearm"] * 4 + ["gunner"] * 4 + ["assassin"] * 2 + ["officer"] * 1)
        return out, "Southern"
    if camp == "G86_Southern_L18":
        _add(["conscript"] * 5 + ["conscript_polearm"] * 4 + ["gunner"] * 4 + ["assassin"] * 3 + ["officer"] * 2)
        return out, "Southern"
    if camp == "G86_Ancient_M16":
        _add(["rf_skeleton_medium_elite"] * 4 + ["rf_skeleton_medium_elite_polearm"] * 4 + ["rf_skeleton_heavy_elite"] * 3 + ["rf_skeleton_decanus"] * 1 + ["skeleton_priest"] * 2)
        return out, "Undead"
    if camp == "G86_Ancient_L20":
        _add(["rf_skeleton_medium_elite"] * 5 + ["rf_skeleton_medium_elite_polearm"] * 4 + ["rf_skeleton_heavy_elite"] * 6 + ["rf_skeleton_legatus"] * 1 + ["skeleton_priest"] * 1)
        return out, "Undead"

    return build_gen84_enemy_camp(camp, tiles, start_uid, epool)


def _schedule_for_origin(origin: str, n_early: int, n_mid: int, n_late: int, oi: int) -> List[Tuple[str, str, str]]:
    """Build deterministic stratified `(tier, camp_name, terrain_pref)` schedule with ~38% lethal Mid/Late weight."""
    is_peas = (origin == "PeasantMilitia")
    early_pool = [
        ("Early_NomadBand9" if is_peas else "Early_NomadBand7", "desert"),
        ("Early_ThrallBand9" if is_peas else "Early_ThrallBand7", "snow"),
        ("Early_ZombieBand8", "plains"),
        ("Early_SkelBand7", "hills"),
        ("Early_BeastPack7", "plains"),
        ("Early_GoblinRaid7", "hills"),
        ("Early_SouthernPatrol7", "desert"),
    ]
    # Mid pool: 5 lethal camps + 5 standard camps (weighted ~40% lethal across mid+late)
    mid_lethal = [
        ("Lethal_BarbChosenUnhold_M", "snow"),
        ("Lethal_GoblinCity_M", "hills"),
        ("Lethal_SouthMortarGun_M", "desert"),
        ("Lethal_OrcSea_M", "hills"),
        ("Lethal_AncientPriestGhost_M", "plains"),
    ]
    mid_std = [
        ("G86_Noble_M12", "plains"),
        ("G86_Nomad_M13", "desert"),
        ("G86_Necro_M14", "plains"),
        ("G86_Beasts_M11", "snow"),
        ("Orc_PeasM15" if is_peas else "Orc_M11", "hills"),
        ("G86_Southern_M15", "desert"),
        ("G86_Ancient_M16", "hills"),
    ]
    late_lethal = [
        ("Lethal_BarbChosenUnhold_PeasL" if is_peas else "Lethal_BarbChosenUnhold_L", "snow"),
        ("Lethal_GoblinCity_PeasL" if is_peas else "Lethal_GoblinCity_L", "hills"),
        ("Lethal_SouthMortarGun_PeasL" if is_peas else "Lethal_SouthMortarGun_L", "desert"),
        ("Lethal_OrcSea_PeasL" if is_peas else "Lethal_OrcSea_L", "hills"),
        ("Lethal_AncientPriestGhost_PeasL" if is_peas else "Lethal_AncientPriestGhost_L", "plains"),
    ]
    late_std = [
        ("Noble_PeasL18" if is_peas else "G86_Noble_L16", "plains"),
        ("G86_Nomad_L16", "desert"),
        ("G86_Necro_L17", "plains"),
        ("G86_Beasts_L14", "snow"),
        ("G86_Southern_L18", "desert"),
        ("Orc_PeasL18" if is_peas else "Orc_L15", "hills"),
        ("G86_Ancient_L20", "hills"),
    ]

    sched: List[Tuple[str, str, str]] = []
    for i in range(n_early):
        c, th = early_pool[(oi * 2 + i) % len(early_pool)]
        sched.append(("early", c, th))

    # Interleave ~38-40% lethal camps cleanly across mid & late
    n_mid_lethal = max(1, int(round(n_mid * 0.38)))
    for i in range(n_mid_lethal):
        c, th = mid_lethal[(oi + i) % len(mid_lethal)]
        sched.append(("mid", c, th))
    for i in range(n_mid - n_mid_lethal):
        c, th = mid_std[(oi * 2 + i) % len(mid_std)]
        sched.append(("mid", c, th))

    n_late_lethal = max(1, int(round(n_late * 0.40)))
    for i in range(n_late_lethal):
        c, th = late_lethal[(oi + i) % len(late_lethal)]
        sched.append(("late", c, th))
    for i in range(n_late - n_late_lethal):
        c, th = late_std[(oi * 2 + i) % len(late_std)]
        sched.append(("late", c, th))
    return sched


# ======================================================================================
# Mandatory Stat Health Table & True Single-Armor Assertion
# ======================================================================================

def print_stat_health_table(snaps: Dict[str, dict], title: str) -> None:
    """Audit effective armor (bp + item), HP, MAtk, MDef, Resolve, Morale per origin & tier."""
    by_ot: Dict[Tuple[str, str], List[dict]] = defaultdict(list)
    enemy_counts: Dict[str, List[int]] = defaultdict(list)
    double_arm_violations = 0
    morale_violations = 0

    for s in snaps.values():
        ori = s["origin"]
        tier = s["difficulty"]
        e_n = sum(1 for a in s["actors"] if a.get("side") == "E")
        enemy_counts[tier].append(e_n)
        for a in s["actors"]:
            if a.get("side") != "P":
                continue
            bp = a.get("baseProps", {})
            its = a.get("items", {})
            bp_b = int(bp.get("bodyArm", 0))
            bp_h = int(bp.get("headArm", 0))
            it_b = int((its.get("body") or {}).get("cond", 0))
            it_h = int((its.get("head") or {}).get("cond", 0))
            eff_b = bp_b + it_b
            eff_h = bp_h + it_h
            is_human = ("undead" not in a.get("flags", []))
            if is_human and it_b > 0 and bp_b > 0:
                double_arm_violations += 1
            if is_human and eff_b > 420:
                double_arm_violations += 1
            if is_human and int(a.get("morale", 0)) < 3:
                morale_violations += 1
            by_ot[(ori, tier)].append({
                "eff_b": eff_b,
                "eff_h": eff_h,
                "hp": int(a.get("hpMax", 0)),
                "msk": int(a.get("props", {}).get("msk", 0)),
                "mdef": int(a.get("props", {}).get("mdef", 0)),
                "brav": int(a.get("props", {}).get("brav", 0)),
                "morale": int(a.get("morale", 0)),
            })

    print(f"\n=== [STAT HEALTH TABLE] {title} (n_battles={len(snaps)}) ===", flush=True)
    print(f"{'Origin':<15} {'Tier':<6} {'N_Bro':>5} | {'BodyArm(min/med/max)':>21} | {'HeadArm(med/max)':>16} | {'HP(med)':>7} | {'MSk(med)':>8} | {'MDef(med)':>9} | {'Mor(min)':>8}", flush=True)
    print("-" * 108, flush=True)
    for ori in ALL_SIX_ORIGINS:
        for tier in ("early", "mid", "late"):
            rows = by_ot.get((ori, tier), [])
            if not rows:
                continue
            bs = [r["eff_b"] for r in rows]
            hs = [r["eff_h"] for r in rows]
            hps = [r["hp"] for r in rows]
            msks = [r["msk"] for r in rows]
            mdefs = [r["mdef"] for r in rows]
            mors = [r["morale"] for r in rows]
            print(
                f"{ori:<15} {tier:<6} {len(rows):>5} | "
                f"{min(bs):>5}/{int(statistics.median(bs)):>5}/{max(bs):>5}     | "
                f"{int(statistics.median(hs)):>7}/{max(hs):>5}   | "
                f"{int(statistics.median(hps)):>7} | {int(statistics.median(msks)):>8} | "
                f"{int(statistics.median(mdefs)):>9} | {min(mors):>8}",
                flush=True,
            )
    for tier in ("early", "mid", "late"):
        ec = enemy_counts.get(tier, [])
        if ec:
            print(f"  [Enemies {tier:<5}] battles={len(ec):3d} | count min={min(ec)} med={statistics.median(ec):.1f} max={max(ec)}", flush=True)
    print(f"  [Audit] double_armor_violations={double_arm_violations} | human_morale_lt3={morale_violations}", flush=True)
    assert double_arm_violations == 0, f"FATAL: Found {double_arm_violations} synthetic double-armor violations!"
    assert morale_violations == 0, f"FATAL: Found {morale_violations} living human morale < 3 violations!"


def _build_split_g86(
    split_name: str,
    out_filename: str,
    n_early: int,
    n_mid: int,
    n_late: int,
    seed_base: int,
    proto_seeds: Tuple[int, ...],
    sealed_blind: bool,
    enable_transfer: bool = False,
) -> dict:
    out_path = DATA_DIR / out_filename
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))

    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, proto_seeds)
    pale_tmpls = _extract_pale_player_templates(proto_seeds)

    snaps: Dict[str, dict] = {}
    used_md5s = set()
    seq_global = 0

    for oi, origin in enumerate(ALL_SIX_ORIGINS):
        sched = _schedule_for_origin(origin, n_early, n_mid, n_late, oi)
        late_seen = 0
        for ti, (tier, camp_name, theme_pref) in enumerate(sched):
            seq_global += 1
            sd = seed_base + seq_global
            if tier == "late":
                late_seen += 1
            use_transfer = (
                enable_transfer
                and tier == "late"
                and late_seen > max(0, n_late - 3)
                and origin != "PaleSovereign"
            )
            salt = 0
            while True:
                rng = random.Random(
                    int(hashlib.sha256(f"g86:{split_name}:{origin}:{tier}:{camp_name}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
                )
                smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                m_md5 = _map_md5({"map": smap})
                if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                    used_md5s.add(m_md5)
                    break
                salt += 1

            p_tiles = _pick_tiles(smap, "P", 18, rng)
            e_tiles = _pick_tiles(smap, "E", 24, rng)
            p_actors, templates, oath, corpse_pool = _build_player_side_g86(
                origin, tier, p_tiles, pale_tmpls, ti, oi, use_transfer
            )
            e_actors, enemy_family = build_gen86_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
            is_lethal = camp_name.startswith("Lethal_")
            form_name = (
                f"{origin}_{tier}_TransferPhalanx"
                if use_transfer
                else (
                    f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}_Ban"
                    if origin == "PaleSovereign"
                    else f"{origin}_{tier}_StdBan"
                )
            )
            key = f"g86_{split_name}_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
            snaps[key] = {
                "key": key,
                "kind": f"g86_{split_name}",
                "split": split_name,
                "origin": origin,
                "campaign": f"G86_{split_name}_{origin}_{tier}_{(ti % 2) + 1}",
                "formation": form_name,
                "enemy_family": enemy_family,
                "is_lethal_camp": is_lethal,
                "terrain": tname,
                "difficulty": tier,
                "opponent_policy": "EnemyBC_v2_Mixed",
                "is_mirror": False,
                "camp": camp_name,
                "seed": sd,
                "oath": oath,
                "corpsePool": corpse_pool,
                "templates": templates,
                "map": smap,
                "actors": p_actors + e_actors,
            }

    expected_n = len(ALL_SIX_ORIGINS) * (n_early + n_mid + n_late)
    assert len(snaps) == expected_n, f"Expected {expected_n} snaps, got {len(snaps)}"
    assert len(used_md5s & all_prior_md5s) == 0, f"FATAL MD5 overlap in {split_name}!"

    print_stat_health_table(snaps, split_name)
    lethal_cnt = sum(1 for s in snaps.values() if s["is_lethal_camp"])
    ml_cnt = sum(1 for s in snaps.values() if s["difficulty"] in ("mid", "late"))
    early_cnt = sum(1 for s in snaps.values() if s["difficulty"] == "early")
    bundle = {
        "version": f"gen86_cross_origin_{split_name}_v1",
        "split": split_name,
        "sealed_blind": sealed_blind,
        "true_single_armor_verified": True,
        "bannerman_verified_mid_late": True,
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "early_fraction": round(early_cnt / len(snaps), 4),
        "lethal_midlate_fraction": round(lethal_cnt / max(1, ml_cnt), 4),
        "checked_prior_files": all_prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "family_counts": dict(Counter(s["enemy_family"] for s in snaps.values())),
        "tier_counts": dict(Counter(s["difficulty"] for s in snaps.values())),
        "origin_counts": dict(Counter(s["origin"] for s in snaps.values())),
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 86 [{split_name}] bundle: count={len(snaps)} | early={bundle['early_fraction']*100:.1f}% | "
        f"lethal_midlate={bundle['lethal_midlate_fraction']*100:.1f}% | fam={bundle['family_counts']} | "
        f"prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def build_train_gen86() -> dict:
    # 6 origins x (15 early + 35 mid + 30 late) = 480 battles (18.75% early, ~38.5% lethal mid/late)
    return _build_split_g86(
        split_name="train86",
        out_filename="snapshots_train_gen86.json",
        n_early=15,
        n_mid=35,
        n_late=30,
        seed_base=861000,
        proto_seeds=TRAIN_SEEDS,
        sealed_blind=False,
        enable_transfer=False,
    )


def build_dev96_gen86() -> dict:
    # 6 origins x (3 early + 7 mid + 6 late) = 96 battles (18.75% early, ~38.5% lethal mid/late)
    return _build_split_g86(
        split_name="dev96_gen86",
        out_filename="snapshots_dev_gen86.json",
        n_early=3,
        n_mid=7,
        n_late=6,
        seed_base=865000,
        proto_seeds=TRAIN_SEEDS,
        sealed_blind=False,
        enable_transfer=False,
    )


def build_blind300_gen86() -> dict:
    # STRICT ONE-SHOT Stage 4 Blind300 ONLY! 6 origins x (9 early + 21 mid + 20 late) = 300 battles
    return _build_split_g86(
        split_name="blind300_gen86",
        out_filename="snapshots_blind_cross_origin_gen86.json",
        n_early=9,
        n_mid=21,
        n_late=20,
        seed_base=869000,
        proto_seeds=HOLDOUT_SEEDS,
        sealed_blind=True,
        enable_transfer=True,
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--split",
        choices=["train_dev", "train86", "dev96", "blind300"],
        required=True,
        help="Use `train_dev` in Stage 0; ONLY run `blind300` in Stage 4 AFTER weights & gates freeze!",
    )
    args = ap.parse_args()
    if args.split == "train_dev":
        build_train_gen86()
        build_dev96_gen86()
    elif args.split == "train86":
        build_train_gen86()
    elif args.split == "dev96":
        build_dev96_gen86()
    else:
        build_blind300_gen86()


if __name__ == "__main__":
    main()
