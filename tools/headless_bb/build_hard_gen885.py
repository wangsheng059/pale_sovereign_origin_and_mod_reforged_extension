#!/usr/bin/env python3
"""Gen 88.5 High-Difficulty Stress Suite, Blind36, HardTrain & MirrorArena36 Builder (`build_hard_gen885.py`).

Creates sharp, non-saturated (`55%-70%` Anchor-0 band), strictly single-armor (`da_v == 0`,
`human_morale_lt3 == 0`), zero-MD5-overlap (`MD5 overlap == 0` across ALL historical `snapshots_*.json`
and mutually across every Gen 88.5 pool) bundles exercising all 13 post-ef33638 rule/balance drifts:
  - Buffed Pale Crusaders (+5% stats, T4 anti-heal aura `crusAuraR=6`, consecrated corpses `isCrus=true`)
  - Per-unit PaleSovereign permanent undead fatigue (`usesFat=true`) + skeleton/zombie balance
  - T4/T7 Mentor free summons (`freeSkel`/`freeZomb`), Necro Surge (`perk.bgp_necro_grandmaster`),
    Corpse Shot (`actives.pale_corpse_shot`), Curse of Ages (`actives.bgp_necro_curse_of_ages`)
  - Reforged `perk.inspiring_presence` (+3 AP banner contact), Row-2 ranged (`perk.rf_through_the_ranks`)
  - Deep snow `bad_terrain=1` (3 AP `defBad`), adverse high-ground/swamp terrain, 24-32+ elite camps
    with 2-3 champions.

Splits:
  - `eval_suite`: builds `snapshots_hard60_gen885.json` (60), `snapshots_hard_serial24_gen885.json` (24),
    `snapshots_hard_blind36_gen885.json` (36, sealed one-shot), and `snapshots_mirror_arena36_gen885.json` (36).
  - `hard_train`: builds `snapshots_hard_train_gen885.json` (240 PvE + 60 SymMirror = 300 battles for Block 4).
  - `all`: builds all five pools sequentially with strict mutual zero MD5 overlap.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import pathlib
import random
import sys
from collections import Counter
from typing import Dict, List, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.build_cross_origin_gen83 import (
    ALL_SIX_ORIGINS,
    _extract_pale_player_templates,
)
from tools.headless_bb.build_cross_origin_gen84 import _load_prior_md5s
from tools.headless_bb.build_cross_origin_gen86 import (
    DATA_DIR,
    _build_player_side_g86,
    _sanitize_human_armor_and_morale,
    print_stat_health_table,
)
from tools.headless_bb.build_cross_origin_gen88 import (
    _clone_enemy_g88,
    _ensure_tactical_mirror_roles,
    _load_merged_enemy_pool,
    _mirror_player_to_enemy,
    _symmetrize_map_horizontal,
)
from tools.headless_bb.build_living_track_b import (
    HOLDOUT_SEEDS,
    TRAIN_SEEDS,
    _gen_living_b_map,
    _map_md5,
    _pick_tiles,
)

LIVING_ORIGINS = (
    "Mercenaries",
    "PeasantMilitia",
    "Gladiators",
    "LoneWolf",
    "DavkulCultists",
)

# Exact Section 2 quotas
HARD60_GROUPS = (
    ("PaleHard", 18),
    ("EliteCamp", 16),
    ("CrusaderDraugrLiving", 8),
    ("HighMechSpecial", 10),
    ("AdverseTerrainMirror", 8),
)
SERIAL24_GROUPS = {
    "PaleHard": 8,
    "EliteCamp": 6,
    "CrusaderDraugrLiving": 3,
    "HighMechSpecial": 4,
    "AdverseTerrainMirror": 3,
}
BLIND36_GROUPS = (
    ("PaleHard", 10),
    ("EliteCamp", 10),
    ("CrusaderDraugrLiving", 5),
    ("HighMechSpecial", 6),
    ("AdverseTerrainMirror", 5),
)
HARD_TRAIN_GROUPS = (
    ("PaleHard", 78),
    ("EliteCamp", 66),
    ("CrusaderDraugrLiving", 36),
    ("HighMechSpecial", 36),
    ("AdverseTerrainMirror", 24),
    ("SymMirrorTrain", 60),
)


def _gen_g885_map(
    rng: random.Random,
    theme_pref: str,
    adverse_mode: str = "normal",
    width: int = 28,
    height: int = 22,
) -> Tuple[dict, str]:
    """Generate procedural map with authentic Gen 88.5 snow `defBad=1`, adverse high ground, or swamp."""
    smap, tname = _gen_living_b_map(rng, theme_pref, width=width, height=height)
    tiles = smap["tiles"]

    if theme_pref == "snow" or adverse_mode == "deep_snow":
        # Replicate live snow `defBad=1` (3 AP across snow ground, ~85% open tiles bad=1)
        for row in tiles:
            if int(row[5]) == 0 and int(row[4]) == 0:
                if rng.random() < 0.85:
                    row[3] = 3
                    row[4] = 1
        tname = "snow_deep"

    if adverse_mode == "uphill_assault":
        # Continuous high-ground advantage for Enemy side (x >= width - 12 at level 2, mid slope level 1, Player at level 0)
        for row in tiles:
            x = int(row[0])
            if x >= width - 12:
                row[2] = 2
            elif x >= width - 15:
                row[2] = 1
            elif x <= 11:
                row[2] = 0
        tname = f"{tname}_uphill"
    elif adverse_mode == "swamp_assault":
        # Heavy swamp center (tt=6, bad=2 -> 4 AP & melee/ranged swamp penalty)
        for row in tiles:
            x, y = int(row[0]), int(row[1])
            if 8 <= x <= width - 11 and 2 <= y <= height - 3 and int(row[5]) == 0:
                if rng.random() < 0.48:
                    row[2] = 0
                    row[3] = 6
                    row[4] = 2
        tname = "swamp_adverse"

    return smap, tname


def _pick_tiles_wide(smap: dict, side: str, count: int, rng: random.Random) -> List[Tuple[int, int]]:
    """Extended tile picker supporting up to 34 enemies cleanly without clipping."""
    w, h = int(smap["width"]), int(smap["height"])
    x_lo, x_hi = (6, 10) if side == "P" else (w - 12, w - 5)
    y_lo, y_hi = (2, h - 3)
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


def _apply_player_drift_rules(
    p_actors: List[dict],
    origin: str,
    tier: str,
    oath: int,
    variant: int,
) -> Tuple[int, int]:
    """Inject Gen 88.5 13-drift player rules: `usesFat`, `inspiring_presence`, Row-2 `through_the_ranks`, T4/T7 summons."""
    free_skel = 0
    free_zomb = 0
    ranged_idx = 0
    for a in p_actors:
        fl = a.get("flags", [])
        efs = a.get("effects", [])
        pks = a.setdefault("perks", [])
        sks = a.setdefault("skills", [])
        its = a.get("items", {})
        mn = its.get("main") or {}
        mn_id = str(mn.get("id", "")).lower()

        # Drift #4: Bannerman Reforged `perk.inspiring_presence` (+3 AP at contact round start)
        if ("banner" in mn_id or "standard" in mn_id) and "pale_battle_standard" not in mn_id:
            if tier in ("mid", "late") and "perk.inspiring_presence" not in pks:
                pks.append("perk.inspiring_presence")

        # Drift #8/#11: Row-2 ranged `perk.rf_through_the_ranks` on half of ranged units
        if mn.get("isRanged", False) or mn.get("isXbow", False) or mn.get("isBow", False):
            if (ranged_idx + variant) % 2 == 0 and "perk.rf_through_the_ranks" not in pks:
                pks.append("perk.rf_through_the_ranks")
            ranged_idx += 1

        # Drift #1/#2/#3/#9/#10: PaleSovereign permanent undead fatigue + Necro Surge + Corpse Shot + Curse + T4/T7 summons
        if origin == "PaleSovereign":
            is_ghost = ("racial.pale_ghost" in efs) or ("ghost" in str(a.get("cls", "")).lower())
            is_summon = "bgp_necro_minion" in fl
            is_undead = "undead" in fl
            if is_undead and not is_ghost and not is_summon:
                a["usesFat"] = True
                if "skeleton" in fl or "skeleton" in str(a.get("cls", "")).lower():
                    # Drift #1 (`dede65d`): permanent skeleton fatigue -10 (floor 75)
                    a["fatMax"] = max(75, int(a.get("fatMax", 95)) - 10)
            if "isChief" in fl:
                if "perk.bgp_necro_grandmaster" not in pks:
                    pks.append("perk.bgp_necro_grandmaster")
                if tier == "late":
                    if "perk.bgp_necro_summon_mastery" not in pks:
                        pks.append("perk.bgp_necro_summon_mastery")
                    if "perk.bgp_necro_flesh_of_iron" not in pks:
                        pks.append("perk.bgp_necro_flesh_of_iron")
                    if "perk.bgp_necro_regeneration" not in pks:
                        pks.append("perk.bgp_necro_regeneration")
                existing_sids = {str(s.get("id", "")) for s in sks}
                if "actives.pale_summon_skeleton" not in existing_sids:
                    sks.append({"id": "actives.pale_summon_skeleton", "ap": 4, "fat": 15, "minR": 1, "maxR": 4, "isAtk": False})
                if "actives.pale_summon_zombie" not in existing_sids:
                    sks.append({"id": "actives.pale_summon_zombie", "ap": 4, "fat": 15, "minR": 1, "maxR": 4, "isAtk": False})
                if "actives.bgp_necro_curse_of_ages" not in existing_sids and oath == 2:
                    sks.append({"id": "actives.bgp_necro_curse_of_ages", "ap": 5, "fat": 18, "minR": 1, "maxR": 7, "isAtk": False, "isAoE": True})
                if "actives.pale_corpse_shot" not in existing_sids and oath == 2:
                    sks.append({"id": "actives.pale_corpse_shot", "ap": 4, "fat": 20, "minR": 1, "maxR": 6, "isAtk": False})
                # T4 mentor (1/1 free summons) vs T7 mentor (2/2 free summons)
                if tier == "mid" or (variant % 4 == 3):
                    free_skel, free_zomb = 1, 1
                else:
                    free_skel, free_zomb = 2, 2

    return free_skel, free_zomb


def _buff_crusader_actor(a: dict, is_high_priest: bool = False) -> dict:
    """Apply post-dede65d +5% Crusader stat buff, consecrated corpse flag, and T4 anti-heal aura radius."""
    a["isCrus"] = True
    if is_high_priest or "effects.pale_crusader_aura_t4" in a.get("effects", []):
        a["crusAuraR"] = 6
    a["hp"] = int(round(int(a.get("hp", 100)) * 1.05))
    a["hpMax"] = int(round(int(a.get("hpMax", a["hp"])) * 1.05))
    a["fatMax"] = int(round(int(a.get("fatMax", 120)) * 1.05))
    for blk_name in ("props", "baseProps"):
        blk = a.get(blk_name)
        if isinstance(blk, dict):
            for k in ("msk", "rsk", "mdef", "rdef", "brav", "init"):
                if k in blk and isinstance(blk[k], (int, float)):
                    blk[k] = int(round(float(blk[k]) * 1.05))
    return a


def _promote_champion(a: dict) -> dict:
    """Promote an enemy actor into an authentic Reforged Champion if not already flagged."""
    efs = a.setdefault("effects", [])
    if "racial.champion" in efs:
        return a
    efs.append("racial.champion")
    a["hp"] = int(round(int(a.get("hp", 100)) * 1.25))
    a["hpMax"] = int(round(int(a.get("hpMax", a["hp"])) * 1.25))
    a["fatMax"] = int(round(int(a.get("fatMax", 120)) * 1.15))
    for blk_name in ("props", "baseProps"):
        blk = a.get(blk_name)
        if isinstance(blk, dict):
            for k in ("msk", "rsk", "mdef", "rdef", "brav", "init"):
                if k in blk and isinstance(blk[k], (int, float)):
                    blk[k] = int(round(float(blk[k]) * 1.15))
            if "dmgMin" in blk:
                blk["dmgMin"] = int(round(float(blk["dmgMin"]) * 1.12))
            if "dmgMax" in blk:
                blk["dmgMax"] = int(round(float(blk["dmgMax"]) * 1.12))
    its = a.get("items", {})
    if isinstance(its, dict):
        for slot in ("body", "head"):
            it = its.get(slot)
            if isinstance(it, dict) and int(it.get("cond", 0)) > 0:
                it["cond"] = int(round(int(it["cond"]) * 1.15))
                it["condMax"] = int(round(int(it.get("condMax", it["cond"])) * 1.15))
    a["name"] = f"Champ_{a.get('name', a.get('cls', 'Elite'))}"
    return a


def _build_hard_enemy_camp(
    group: str,
    variant: int,
    origin: str,
    tiles: List[Tuple[int, int]],
    start_uid: int,
    epool: Dict[str, dict],
    difficulty_bump: int = 0,
) -> Tuple[List[dict], str, str, str, str]:
    """Return `(enemy_actors, camp_name, enemy_family, theme_pref, adverse_mode)`.

    `difficulty_bump` (`0`, `1`, `2`, ...) allows automatic re-calibration if Anchor 0 win rate
    exceeds the target `55%-70%` sharp gradient band.
    """
    out: List[dict] = []
    # Leave >= 20 actor slots below MAX_ACTORS=64 for summons/raises/Lich Guard
    max_e = min(len(tiles), max(16, 44 - start_uid))

    def _pick_proto(key: str) -> dict:
        for cand in (key, key.lower()):
            if cand in epool:
                return epool[cand]
        tok = key.lower().replace("rf_", "").split("_")[0]
        for k, v in epool.items():
            if tok in k.lower():
                return v
        return next(iter(epool.values()))

    def _add(keys: List[str], champ_indices: Tuple[int, ...] = ()):
        for k in keys:
            if len(out) >= max_e:
                break
            a = _clone_enemy_g88(_pick_proto(k), start_uid + len(out), tiles[len(out)])
            if "crusader" in k.lower() or "pale_crusader" in str(a.get("cls", "")).lower():
                _buff_crusader_actor(a, is_high_priest=("highpriest" in k.lower() or "high_priest" in str(a.get("cls", "")).lower()))
            if len(out) in champ_indices:
                _promote_champion(a)
            out.append(a)

    extra_ch = difficulty_bump
    is_peas = origin == "PeasantMilitia"
    pe_add = 2 if is_peas else 0

    if group == "PaleHard":
        mode = variant % 6
        if mode == 0:
            # Buffed Pale Crusaders Grand Crusade (T4 anti-heal aura + consecrated corpses + 2 champions, ~19-20 units)
            keys = (
                ["PaleCrusaderHighPriest"] * 1
                + ["PaleCrusaderPaladinExemplar"] * (1 + extra_ch)
                + ["PaleCrusaderWitchHunterChamp_champ"] * 1
                + ["PaleCrusaderPaladin"] * 3
                + ["PaleCrusaderOathbringer"] * 3
                + ["PaleCrusaderPriest"] * 2
                + ["PaleCrusaderBattleMonk"] * 3
                + ["PaleCrusaderWitchHunter"] * 3
                + ["PaleCrusaderMonk"] * (3 + extra_ch)
            )
            _add(keys, champ_indices=(1,))
            return out, "G885_Pale_CrusaderGrandCrusade", "DraugrCrusaders", "plains", "normal"
        elif mode == 1:
            # High-tier Draugr Frost Host on deep snow (~24-25 units)
            hero_c = "RF_DraugrHero_champ" if "RF_DraugrHero_champ" in epool else "RF_DraugrHero"
            keys = (
                [hero_c] * (2 + extra_ch)
                + ["RF_DraugrHero"] * 2
                + ["RF_DraugrHuskarl"] * (8 + extra_ch)
                + ["RF_DraugrShaman"] * 3
                + ["RF_DraugrWarrior"] * 7
                + ["RF_DraugrThrall"] * 3
            )
            _add(keys, champ_indices=(0, 1, 4))
            return out, "G885_Pale_DraugrFrostHost", "DraugrCrusaders", "snow", "deep_snow"
        elif mode == 2:
            # 25-26 Heavy Noble Royal Host with 3 Champions (midpoint between 24 and 27)
            keys = (
                ["Knight_champ"] * (2 + extra_ch)
                + ["RF_KnightAnointed"] * 2
                + ["RF_Marshal"] * 1
                + ["Greatsword"] * 4
                + ["RF_FootmanHeavy"] * 6
                + ["RF_BillmanHeavy"] * 5
                + ["RF_ArbalesterHeavy"] * 4
                + ["StandardBearer"]
                + ["Sergeant"]
            )
            _add(keys, champ_indices=(0, 1, 2))
            return out, "G885_Pale_NobleRoyalHost26", "Nobles", "hills", "normal"
        elif mode == 3:
            # Ancient Dead Multi-Priest Legatus Legion (~20-21 units)
            leg_c = "RF_SkeletonLegatus_champ" if "RF_SkeletonLegatus_champ" in epool else "RF_SkeletonLegatus"
            keys = (
                [leg_c] * 1
                + ["SkeletonPriest"] * (2 + extra_ch)
                + ["RF_Banshee"] * 1
                + ["Ghost"] * 1
                + ["RF_SkeletonHeavyElite"] * (6 + extra_ch)
                + ["RF_SkeletonMediumElitePolearm"] * 5
                + ["RF_SkeletonMediumElite"] * 4
            )
            _add(keys, champ_indices=(0,))
            return out, "G885_Pale_AncientMultiPriest20", "Undead", "plains", "normal"
        elif mode == 4:
            # Barbarian Chosen + Multi Frost Unholds on deep snow (~22-23 units, midpoint)
            king = "BarbarianChampion_champ" if "BarbarianChampion_champ" in epool else "BarbarianChampion"
            keys = (
                [king] * (2 + extra_ch)
                + ["BarbarianChampion"] * 1
                + ["BarbarianUnholdFrost"] * 3
                + ["BarbarianChosen"] * (8 + extra_ch)
                + ["BarbarianBeastmaster"] * 2
                + ["BarbarianDrummer"] * 1
                + ["BarbarianMarauder"] * 5
            )
            _add(keys, champ_indices=(0, 1, 6))
            return out, "G885_Pale_BarbSnowChosenUnhold", "Barbarians", "snow", "deep_snow"
        else:
            # Apex Special Monsters (trimmed to prevent 32-round stall, ~17 units)
            keys = (
                ["Hexe"] * 1
                + ["Lindwurm"] * (2 + extra_ch)
                + ["Schrat"] * 2
                + ["RF_Banshee"] * 1
                + ["GhoulHIGH"] * 5
                + ["Serpent"] * 4
                + ["DirewolfHIGH"] * 2
            )
            _add(keys, champ_indices=(1,))
            return out, "G885_Pale_ApexMonsterHost", "Beasts", "hills", "normal"

    elif group == "EliteCamp":
        mode = variant % 4
        if mode == 0:
            # Orc Sea 26-28 + 3 Champions (midpoint between 24 and 28)
            wl = "OrcWarlord_champ" if "OrcWarlord_champ" in epool else "OrcWarlord"
            keys = (
                [wl] * (2 + extra_ch)
                + ["OrcWarrior"] * (9 + pe_add + extra_ch)
                + ["OrcBerserker"] * 7
                + ["OrcYoung"] * 8
            )
            _add(keys, champ_indices=(0, 1, 2))
            return out, "G885_Elite_OrcSeaChamps26", "Orcs", "hills", "normal"
        elif mode == 1:
            # Barbarian Snow Chosen + Multi Frost Unholds (~24-26 units, 3 Champions, midpoint)
            king = "BarbarianChampion_champ" if "BarbarianChampion_champ" in epool else "BarbarianChampion"
            keys = (
                [king] * (2 + extra_ch)
                + ["BarbarianChampion"] * 1
                + ["BarbarianUnholdFrost"] * 3
                + ["BarbarianUnhold"] * 1
                + ["BarbarianChosen"] * (8 + pe_add + extra_ch)
                + ["BarbarianBeastmaster"] * 2
                + ["BarbarianDrummer"] * 2
                + ["BarbarianMarauder"] * 5
            )
            _add(keys, champ_indices=(0, 1, 7))
            return out, "G885_Elite_BarbSnowChosen24", "Barbarians", "snow", "deep_snow"
        elif mode == 2:
            # Noble Royal Guard 25-27 + 3 Champions (midpoint)
            keys = (
                ["Knight_champ"] * (2 + extra_ch)
                + ["RF_KnightAnointed"] * 2
                + ["RF_Marshal"] * 1
                + ["Greatsword"] * 4
                + ["RF_FootmanHeavy"] * (6 + pe_add)
                + ["RF_BillmanHeavy"] * 5
                + ["RF_ArbalesterHeavy"] * 4
                + ["StandardBearer"]
                + ["Sergeant"]
            )
            _add(keys, champ_indices=(0, 1, 2))
            return out, "G885_Elite_NobleRoyalGuard26", "Nobles", "hills", "normal"
        else:
            # Southern Gunner + Double Mortar + Assassins 28-30 + 3 Champions
            keys = (
                ["Officer"] * 3
                + ["Assassin"] * (5 + extra_ch)
                + ["Mortar"] * 2
                + ["Engineer"] * 2
                + ["Gunner"] * (7 + extra_ch)
                + ["ConscriptPolearm"] * 5
                + ["Conscript"] * (6 + pe_add)
            )
            _add(keys, champ_indices=(0, 1, 3, 4))
            return out, "G885_Elite_SouthernMortarHost30", "SouthernNomads", "desert", "normal"

    elif group == "CrusaderDraugrLiving":
        if variant % 2 == 0:
            # Buffed Pale Crusaders vs Living Origins (~19-21 units, 2 Champions)
            keys = (
                ["PaleCrusaderHighPriest"] * 1
                + ["PaleCrusaderPaladinExemplar"] * (1 + extra_ch)
                + ["PaleCrusaderWitchHunterChamp_champ"] * 1
                + ["PaleCrusaderPaladin"] * 3
                + ["PaleCrusaderOathbringer"] * 3
                + ["PaleCrusaderPriest"] * 2
                + ["PaleCrusaderBattleMonk"] * 3
                + ["PaleCrusaderWitchHunter"] * 3
                + ["PaleCrusaderMonk"] * (3 + pe_add)
            )
            _add(keys, champ_indices=(1,))
            return out, "G885_Living_CrusaderInquisition20", "DraugrCrusaders", "plains", "normal"
        else:
            # Draugr Frost Host vs Living Origins (~24-26 units)
            hero_c = "RF_DraugrHero_champ" if "RF_DraugrHero_champ" in epool else "RF_DraugrHero"
            keys = (
                [hero_c] * (2 + extra_ch)
                + ["RF_DraugrHero"] * 2
                + ["RF_DraugrHuskarl"] * (8 + pe_add + extra_ch)
                + ["RF_DraugrShaman"] * 3
                + ["RF_DraugrWarrior"] * 7
                + ["RF_DraugrThrall"] * 3
            )
            _add(keys, champ_indices=(0, 1, 4))
            return out, "G885_Living_DraugrFrostLegion25", "DraugrCrusaders", "snow", "deep_snow"

    elif group == "HighMechSpecial":
        mode = variant % 4
        if mode == 0:
            # Hexe + Frost Unhold + High Ghouls + Direwolves (~17-18 units, avoids 32-round Hexe stall)
            keys = (
                ["Hexe"] * 2
                + ["UnholdFrost"] * (1 + extra_ch)
                + ["Unhold"] * 2
                + ["GhoulHIGH"] * 4
                + ["DirewolfHIGH"] * 5
                + ["Serpent"] * 3
            )
            _add(keys, champ_indices=(2,))
            return out, "G885_Spec_HexeUnholdGuard17", "Beasts", "hills", "normal"
        elif mode == 1:
            # Schrat + Lindwurm + Serpents (~15 units)
            keys = (
                ["Lindwurm"] * (2 + extra_ch)
                + ["Schrat"] * 2
                + ["Serpent"] * 5
                + ["RF_Banshee"] * 1
                + ["GhoulHIGH"] * 4
            )
            _add(keys, champ_indices=(0,))
            return out, "G885_Spec_SchratLindwurm14", "Beasts", "hills", "normal"
        elif mode == 2:
            # High Ghouls + Banshees + Vampire Lord + Flesh Golems (~17-18 units)
            keys = (
                ["RF_VampireLord"] * (1 + extra_ch)
                + ["Vampire"] * 3
                + ["RF_Banshee"] * 2
                + ["GreaterFleshGolem"] * 2
                + ["GhoulHIGH"] * 5
                + ["Necromancer"] * 1
                + ["RF_ZombieHero"] * 3
            )
            _add(keys, champ_indices=(0, 8))
            return out, "G885_Spec_VampBansheeGolem17", "Undead", "plains", "normal"
        else:
            # Multi-Necro + Flesh Golems + Ancient Multi-Priest + Goblin City Shaman variant (~20-21 units)
            if variant % 8 == 7:
                ov = "GoblinOverseer_champ" if "GoblinOverseer_champ" in epool else "GoblinOverseer"
                keys = (
                    [ov] * (2 + extra_ch)
                    + ["GoblinShaman"] * 4
                    + ["GoblinAmbusher"] * 10
                    + ["GoblinWolfrider"] * 5
                    + ["GoblinSkirmisher"] * (8 + pe_add)
                )
                _add(keys, champ_indices=(0, 1, 6))
                return out, "G885_Spec_GoblinCityShaman29", "Goblins", "hills", "uphill_assault"
            leg_c = "RF_SkeletonLegatus_champ" if "RF_SkeletonLegatus_champ" in epool else "RF_SkeletonLegatus"
            keys = (
                [leg_c] * 1
                + ["SkeletonPriest"] * 2
                + ["Necromancer"] * 1
                + ["GreaterFleshGolem"] * 2
                + ["RF_Banshee"] * 1
                + ["RF_SkeletonHeavyElite"] * (6 + extra_ch)
                + ["RF_SkeletonMediumElitePolearm"] * 5
                + ["RF_ZombieOrcWarrior"] * 3
            )
            _add(keys, champ_indices=(0,))
            return out, "G885_Spec_AncientNecroGolem21", "Undead", "plains", "normal"

    else:
        # AdverseTerrainMirror (non-mirror half: uphill / swamp / snow adverse assault)
        mode = variant % 3
        if mode == 0:
            # Uphill assault against Brigand Mercenary Kings + Sharpshooters
            keys = (
                ["HedgeKnight_champ"] * (2 + extra_ch)
                + ["RF_BanditBaron"] * 2
                + ["MasterArcher"] * 3
                + ["RF_BanditSharpshooter"] * 4
                + ["RF_BanditMarauder"] * 4
                + ["RF_BanditOutlaw"] * 4
                + ["RF_BanditRaiderTough"] * (5 + pe_add)
            )
            _add(keys, champ_indices=(0, 1, 2))
            return out, "G885_Adverse_UphillBrigandKings24", "Brigands", "hills", "uphill_assault"
        elif mode == 1:
            # Swamp adverse assault vs Nomad Champions + Executioners + Stalkers
            nl = "NomadLeader_champ" if "NomadLeader_champ" in epool else "NomadLeader"
            keys = (
                [nl] * (2 + extra_ch)
                + ["Executioner"] * 4
                + ["DesertDevil"] * 3
                + ["DesertStalker"] * 4
                + ["NomadArcher"] * 5
                + ["NomadOutlaw"] * (7 + pe_add)
            )
            _add(keys, champ_indices=(0, 1, 2))
            return out, "G885_Adverse_SwampNomadChamps25", "SouthernNomads", "plains", "swamp_assault"
        else:
            # Deep snow adverse assault vs Goblin City / Barbarian Chosen
            king = "BarbarianChampion_champ" if "BarbarianChampion_champ" in epool else "BarbarianChampion"
            keys = (
                [king] * (2 + extra_ch)
                + ["BarbarianUnholdFrost"] * 3
                + ["BarbarianChosen"] * (8 + extra_ch)
                + ["BarbarianDrummer"] * 2
                + ["BarbarianBeastmaster"] * 2
                + ["BarbarianMarauder"] * (5 + pe_add)
            )
            _add(keys, champ_indices=(0, 1, 5))
            return out, "G885_Adverse_DeepSnowBarb22", "Barbarians", "snow", "deep_snow"


def _build_g885_pool(
    split_name: str,
    out_filename: str,
    group_quotas: Tuple[Tuple[str, int], ...],
    seed_base: int,
    proto_seeds: Tuple[int, ...],
    sealed_blind: bool,
    difficulty_bump: int = 0,
    extra_prior_md5s: set | None = None,
    cached_prior: Tuple[set, int] | None = None,
) -> Tuple[dict, set]:
    out_path = DATA_DIR / out_filename
    if cached_prior is not None:
        all_prior_md5s, all_prior_files = cached_prior
    else:
        all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))
    if extra_prior_md5s:
        all_prior_md5s = all_prior_md5s | extra_prior_md5s
    epool = _load_merged_enemy_pool(proto_seeds)
    pale_tmpls = _extract_pale_player_templates(proto_seeds)

    snaps: Dict[str, dict] = {}
    used_md5s = set()
    origin_seen = Counter()
    seq_i = 0

    for grp, q in group_quotas:
        for gi in range(q):
            seq_i += 1
            sd = seed_base + seq_i

            if grp == "PaleHard":
                origin = "PaleSovereign"
                tier = "late"
                is_mirror = False
            elif grp == "EliteCamp":
                origin = LIVING_ORIGINS[gi % len(LIVING_ORIGINS)]
                tier = "late"
                is_mirror = False
            elif grp == "CrusaderDraugrLiving":
                origin = LIVING_ORIGINS[(gi + 1) % len(LIVING_ORIGINS)]
                tier = "late"
                is_mirror = False
            elif grp == "HighMechSpecial":
                # Mix PaleSovereign + 5 living origins
                origin = ALL_SIX_ORIGINS[gi % len(ALL_SIX_ORIGINS)]
                tier = "late"
                is_mirror = False
            elif grp == "AdverseTerrainMirror":
                origin = ALL_SIX_ORIGINS[gi % len(ALL_SIX_ORIGINS)]
                is_mirror = (gi % 2 == 1)
                tier = ("early", "mid", "late")[gi % 3] if is_mirror else "late"
            elif grp == "SymMirrorTrain":
                origin = ALL_SIX_ORIGINS[gi % len(ALL_SIX_ORIGINS)]
                tier = ("early", "mid", "late")[(gi // len(ALL_SIX_ORIGINS)) % 3]
                is_mirror = True
            else:
                raise ValueError(f"Unknown group: {grp}")

            oi = ALL_SIX_ORIGINS.index(origin)
            ti = origin_seen[origin]
            origin_seen[origin] += 1

            # Determine map style
            if is_mirror:
                theme_pref = ("plains", "hills", "snow")[gi % 3]
                adverse_mode = "deep_snow" if theme_pref == "snow" else "normal"
            elif grp == "PaleHard":
                mode_p = gi % 6
                theme_pref = ("plains", "snow", "hills", "plains", "snow", "hills")[mode_p]
                adverse_mode = "deep_snow" if theme_pref == "snow" else "normal"
            elif grp == "EliteCamp":
                mode_e = gi % 4
                theme_pref = ("hills", "snow", "hills", "desert")[mode_e]
                adverse_mode = "deep_snow" if theme_pref == "snow" else "normal"
            elif grp == "CrusaderDraugrLiving":
                theme_pref = "plains" if gi % 2 == 0 else "snow"
                adverse_mode = "deep_snow" if theme_pref == "snow" else "normal"
            elif grp == "HighMechSpecial":
                theme_pref = ("hills", "hills", "plains", "hills")[gi % 4]
                adverse_mode = "uphill_assault" if (gi % 8 == 7) else "normal"
            else:
                # AdverseTerrainMirror PvE half
                m_adv = (gi // 2) % 3
                theme_pref = ("hills", "plains", "snow")[m_adv]
                adverse_mode = ("uphill_assault", "swamp_assault", "deep_snow")[m_adv]

            salt = 0
            while True:
                rng = random.Random(
                    int(
                        hashlib.sha256(
                            f"g885:{split_name}:{grp}:{origin}:{tier}:{sd}:{difficulty_bump}:{salt}".encode()
                        ).hexdigest()[:8],
                        16,
                    )
                )
                smap, tname = _gen_g885_map(rng, theme_pref, adverse_mode=adverse_mode, width=28, height=22)
                if is_mirror:
                    smap = _symmetrize_map_horizontal(smap)
                m_md5 = _map_md5({"map": smap})
                if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                    used_md5s.add(m_md5)
                    break
                salt += 1

            p_tiles = _pick_tiles_wide(smap, "P", 18, rng)
            e_tiles = _pick_tiles_wide(smap, "E", 34, rng)
            use_transfer = (tier == "late" and (gi % 4 == 3) and origin != "PaleSovereign" and not is_mirror)
            p_actors, templates, oath, corpse_pool = _build_player_side_g86(
                origin, tier, p_tiles, pale_tmpls, ti, oi, use_transfer
            )
            free_skel, free_zomb = _apply_player_drift_rules(p_actors, origin, tier, oath, gi)

            if is_mirror:
                p_actors = _ensure_tactical_mirror_roles(p_actors, tier, origin, p_tiles, gi)
                _apply_player_drift_rules(p_actors, origin, tier, oath, gi)
                perturb = False if grp == "SymMirrorTrain" else (gi % 4 == 3)
                e_actors = _mirror_player_to_enemy(p_actors, smap, e_tiles, rng, perturb=perturb)
                camp_name = f"G885_Mirror_{origin}_{tier}_{'Perturb' if perturb else 'Exact'}"
                fam = "Mirror"
                is_lethal = True
            else:
                e_actors, camp_name, fam, _, _ = _build_hard_enemy_camp(
                    grp, gi // 2 if grp == "AdverseTerrainMirror" else gi, origin, e_tiles, len(p_actors), epool, difficulty_bump
                )
                is_lethal = True

            _sanitize_human_armor_and_morale(p_actors)
            assert len(p_actors) + len(e_actors) <= 52, f"Too many initial actors ({len(p_actors)}+{len(e_actors)})!"

            form_name = (
                f"{origin}_{tier}_Mirror"
                if is_mirror
                else (
                    f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}_G885"
                    if origin == "PaleSovereign"
                    else f"{origin}_{tier}_G885"
                )
            )
            key = f"g885_{split_name}_{grp}_{origin}_{fam}_{tier}_{camp_name}_s{sd}_{tname}"
            snap_obj = {
                "key": key,
                "kind": f"g885_{split_name}",
                "split": split_name,
                "hard_group": grp,
                "origin": origin,
                "campaign": f"G885_{split_name}_{grp}_{origin}_{(gi % 2) + 1}",
                "formation": form_name,
                "enemy_family": fam,
                "is_lethal_camp": is_lethal,
                "terrain": tname,
                "difficulty": tier,
                "opponent_policy": "Mirror_Sym_PlanB" if is_mirror else "EnemyBC_v4_5_Mixed",
                "is_mirror": is_mirror,
                "camp": camp_name,
                "seed": sd,
                "oath": oath,
                "corpsePool": corpse_pool,
                "templates": templates,
                "map": smap,
                "actors": p_actors + e_actors,
            }
            if free_skel > 0:
                snap_obj["freeSkel"] = free_skel
            if free_zomb > 0:
                snap_obj["freeZomb"] = free_zomb
            snaps[key] = snap_obj

    expected_n = sum(q for _, q in group_quotas)
    assert len(snaps) == expected_n, f"Expected {expected_n}, got {len(snaps)}"
    assert len(used_md5s & all_prior_md5s) == 0, f"FATAL MD5 overlap in {split_name}!"

    print_stat_health_table(snaps, split_name)
    # Audit living human enemies for da_v == 0
    e_da_v = 0
    for s in snaps.values():
        for a in s["actors"]:
            if a.get("side") == "E":
                fl = a.get("flags", [])
                if "human" in fl and "undead" not in fl and "beast" not in fl:
                    bp = a.get("baseProps", {})
                    its = a.get("items", {})
                    if int(bp.get("bodyArm", 0)) > 0 and int((its.get("body") or {}).get("cond", 0)) > 0:
                        e_da_v += 1
    assert e_da_v == 0, f"FATAL: Found {e_da_v} living human enemy double-armor violations!"

    bundle = {
        "version": f"gen885_{split_name}_v1",
        "split": split_name,
        "sealed_blind": sealed_blind,
        "difficulty_bump": difficulty_bump,
        "true_single_armor_verified": True,
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "checked_prior_files": all_prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "enemy_double_armor_violations": e_da_v,
        "group_counts": dict(Counter(s["hard_group"] for s in snaps.values())),
        "family_counts": dict(Counter(s["enemy_family"] for s in snaps.values())),
        "origin_counts": dict(Counter(s["origin"] for s in snaps.values())),
        "terrain_counts": dict(Counter(s["terrain"] for s in snaps.values())),
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 88.5 [{split_name}] count={len(snaps)} bump={difficulty_bump} | "
        f"groups={bundle['group_counts']} | fam={bundle['family_counts']} | ori={bundle['origin_counts']} | "
        f"prior_overlap=0 -> {out_path}",
        flush=True,
    )
    return bundle, used_md5s


def _build_serial24_from_hard60(hard60_bundle: dict) -> dict:
    """Stratified selection of 24 battles from hard60 preserving exact Section 2 quotas, all families, and balanced origins."""
    out_path = DATA_DIR / "snapshots_hard_serial24_gen885.json"
    snaps_60 = hard60_bundle["snapshots"]
    by_grp: Dict[str, List[Tuple[str, dict]]] = {g: [] for g in SERIAL24_GROUPS}
    for k in sorted(snaps_60.keys()):
        s = snaps_60[k]
        by_grp[s["hard_group"]].append((k, s))

    picked: Dict[str, dict] = {}
    fam_cnt: Counter = Counter()
    ori_cnt: Counter = Counter()
    camp_cnt: Counter = Counter()

    for grp, target_n in SERIAL24_GROUPS.items():
        items = list(by_grp[grp])
        for _ in range(target_n):
            # Greedy diversity scoring: maximize unseen enemy_family, balance origins, avoid duplicate camps
            best_idx = 0
            best_score = -1e9
            for idx, (k, s) in enumerate(items):
                if k in picked:
                    continue
                fam = s["enemy_family"]
                ori = s["origin"]
                camp = s["camp"]
                sc = 0.0
                if fam_cnt[fam] == 0:
                    sc += 50.0
                else:
                    sc -= 8.0 * fam_cnt[fam]
                if ori != "PaleSovereign":
                    sc -= 12.0 * ori_cnt[ori]
                if camp_cnt[camp] == 0:
                    sc += 10.0
                else:
                    sc -= 6.0 * camp_cnt[camp]
                if "snow" in s.get("terrain", ""):
                    sc += 2.0
                if sc > best_score:
                    best_score = sc
                    best_idx = idx
            k, s = items[best_idx]
            picked[k] = copy.deepcopy(s)
            fam_cnt[s["enemy_family"]] += 1
            ori_cnt[s["origin"]] += 1
            camp_cnt[s["camp"]] += 1

    assert len(picked) == 24, f"Expected 24 serial snaps, got {len(picked)}"
    bundle = {
        "version": "gen885_hard_serial24_v1",
        "split": "hard_serial24_gen885",
        "parent_split": "hard60_gen885",
        "sealed_blind": False,
        "difficulty_bump": hard60_bundle.get("difficulty_bump", 0),
        "true_single_armor_verified": True,
        "count": len(picked),
        "prior_overlap_md5_count": 0,
        "group_counts": dict(Counter(s["hard_group"] for s in picked.values())),
        "family_counts": dict(Counter(s["enemy_family"] for s in picked.values())),
        "origin_counts": dict(Counter(s["origin"] for s in picked.values())),
        "snapshots": picked,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 88.5 [hard_serial24_gen885] count=24 | "
        f"groups={bundle['group_counts']} | fam={bundle['family_counts']} | ori={bundle['origin_counts']} -> {out_path}",
        flush=True,
    )
    return bundle


def _build_mirror_arena36(
    seed_base: int = 885900,
    extra_prior_md5s: set | None = None,
    cached_prior: Tuple[set, int] | None = None,
) -> Tuple[dict, set]:
    """Build 36 symmetric 6-origin Early/Mid/Late horizontal mirror seeds (x2 home/away = 72 games)."""
    out_path = DATA_DIR / "snapshots_mirror_arena36_gen885.json"
    if cached_prior is not None:
        all_prior_md5s, all_prior_files = cached_prior
    else:
        all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))
    if extra_prior_md5s:
        all_prior_md5s = all_prior_md5s | extra_prior_md5s
    pale_tmpls = _extract_pale_player_templates(HOLDOUT_SEEDS)

    snaps: Dict[str, dict] = {}
    used_md5s = set()
    seq = 0
    # 6 origins x 3 tiers (early, mid, late) x 2 variants = 36 symmetric seeds
    for rep in range(2):
        for ti, tier in enumerate(("early", "mid", "late")):
            for oi, origin in enumerate(ALL_SIX_ORIGINS):
                seq += 1
                sd = seed_base + seq
                theme_pref = ("plains", "hills", "snow")[(ti + rep) % 3]
                adverse_mode = "deep_snow" if theme_pref == "snow" else "normal"
                salt = 0
                while True:
                    rng = random.Random(
                        int(hashlib.sha256(f"g885:mirror_arena36:{origin}:{tier}:{rep}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
                    )
                    smap, tname = _gen_g885_map(rng, theme_pref, adverse_mode=adverse_mode, width=28, height=22)
                    smap = _symmetrize_map_horizontal(smap)
                    m_md5 = _map_md5({"map": smap})
                    if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                        used_md5s.add(m_md5)
                        break
                    salt += 1

                p_tiles = _pick_tiles_wide(smap, "P", 18, rng)
                e_tiles = _pick_tiles_wide(smap, "E", 24, rng)
                p_actors, templates, oath, corpse_pool = _build_player_side_g86(
                    origin, tier, p_tiles, pale_tmpls, rep * 3 + ti, oi, False
                )
                p_actors = _ensure_tactical_mirror_roles(p_actors, tier, origin, p_tiles, seq)
                free_skel, free_zomb = _apply_player_drift_rules(p_actors, origin, tier, oath, seq)
                _sanitize_human_armor_and_morale(p_actors)
                e_actors = _mirror_player_to_enemy(p_actors, smap, e_tiles, rng, perturb=False)

                key = f"g885_mirror36_{seq:02d}_{origin}_{tier}_v{rep}_s{sd}_{tname}"
                snap_obj = {
                    "key": key,
                    "kind": "g885_mirror_arena36",
                    "split": "mirror_arena36_gen885",
                    "origin": origin,
                    "campaign": f"G885_Mirror36_{origin}_{tier}_{rep}",
                    "formation": f"{origin}_{tier}_MirrorExact",
                    "enemy_family": "Mirror",
                    "is_lethal_camp": False,
                    "terrain": tname,
                    "difficulty": tier,
                    "opponent_policy": "Mirror_Arena_Isolated",
                    "is_mirror": True,
                    "camp": f"Mirror36_{origin}_{tier}_v{rep}",
                    "seed": sd,
                    "oath": oath,
                    "corpsePool": corpse_pool,
                    "templates": templates,
                    "map": smap,
                    "actors": p_actors + e_actors,
                }
                if free_skel > 0:
                    snap_obj["freeSkel"] = free_skel
                if free_zomb > 0:
                    snap_obj["freeZomb"] = free_zomb
                snaps[key] = snap_obj

    assert len(snaps) == 36
    assert len(used_md5s & all_prior_md5s) == 0
    print_stat_health_table(snaps, "mirror_arena36_gen885")
    bundle = {
        "version": "gen885_mirror_arena36_v1",
        "split": "mirror_arena36_gen885",
        "sealed_blind": True,
        "true_single_armor_verified": True,
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "checked_prior_files": all_prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "origin_counts": dict(Counter(s["origin"] for s in snaps.values())),
        "tier_counts": dict(Counter(s["difficulty"] for s in snaps.values())),
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(f"Generated Gen 88.5 [mirror_arena36_gen885] count=36 prior_overlap=0 -> {out_path}", flush=True)
    return bundle, used_md5s


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--split",
        choices=["eval_suite", "hard_train", "mirror36", "all"],
        default="all",
    )
    ap.add_argument(
        "--difficulty-bump",
        type=int,
        default=0,
        help="Optional difficulty bump (0, 1, 2) if Anchor 0 win rate exceeds 75% on hard60.",
    )
    args = ap.parse_args()

    g885_paths = tuple(
        DATA_DIR / fn
        for fn in (
            "snapshots_hard60_gen885.json",
            "snapshots_hard_serial24_gen885.json",
            "snapshots_hard_blind36_gen885.json",
            "snapshots_mirror_arena36_gen885.json",
            "snapshots_hard_train_gen885.json",
        )
    )
    cached_prior = _load_prior_md5s(exclude_paths=g885_paths)

    acc_md5s: set = set()
    if args.split in ("eval_suite", "all"):
        b60, m60 = _build_g885_pool(
            "hard60_gen885",
            "snapshots_hard60_gen885.json",
            HARD60_GROUPS,
            885100,
            TRAIN_SEEDS,
            sealed_blind=False,
            difficulty_bump=args.difficulty_bump,
            extra_prior_md5s=acc_md5s,
            cached_prior=cached_prior,
        )
        acc_md5s |= m60
        _build_serial24_from_hard60(b60)
        _, m36 = _build_g885_pool(
            "hard_blind36_gen885",
            "snapshots_hard_blind36_gen885.json",
            BLIND36_GROUPS,
            885400,
            HOLDOUT_SEEDS,
            sealed_blind=True,
            difficulty_bump=args.difficulty_bump,
            extra_prior_md5s=acc_md5s,
            cached_prior=cached_prior,
        )
        acc_md5s |= m36

    if args.split in ("mirror36", "all", "eval_suite"):
        _, mm = _build_mirror_arena36(885900, extra_prior_md5s=acc_md5s, cached_prior=cached_prior)
        acc_md5s |= mm

    if args.split in ("hard_train", "all"):
        _build_g885_pool(
            "hard_train_gen885",
            "snapshots_hard_train_gen885.json",
            HARD_TRAIN_GROUPS,
            885600,
            TRAIN_SEEDS,
            sealed_blind=False,
            difficulty_bump=args.difficulty_bump,
            extra_prior_md5s=acc_md5s,
            cached_prior=cached_prior,
        )


if __name__ == "__main__":
    main()
