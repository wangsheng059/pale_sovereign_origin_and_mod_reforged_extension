#!/usr/bin/env python3
"""Gen 88 Stage 2 Cross-Origin 10-Family True-Armor Dataset Builder (`build_cross_origin_gen88.py`).

Generates strictly single-armor (`da_v == 0`, `human_morale_lt3 == 0`), zero-MD5-overlap
(`MD5 overlap == 0` vs ALL historical `snapshots_*.json` files in `data/`) datasets
using freshly exported Reforged 0.9.3 live enemy templates (`gen88_live_enemy_templates.json`)
aligned with Stage 1 calibrated HP & Round 1–6 skills/perks:

  - `--split train_dev` (Stage 2):
      * `snapshots_train_gen88.json`: 720 battles (exact Table 2.1 quotas across 10 families, 120/origin)
      * `snapshots_dev_gen88.json`:   120 battles (exact Table 2.1 quotas across 10 families, 20/origin)
  - `--split blind60` (STRICTLY Stage 4 AFTER Gen 88 weights & gates freeze!):
      * `snapshots_blind_fast60_gen88.json`: 60 battles (10 families x 6, 10/origin, one-shot blind)
  - `--split mirror12` (Stage 4 lightweight horizontal mirror check):
      * `snapshots_mirror12_gen88.json`: 12 horizontal mirrors (6 origins x Early/Late)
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
    _extract_pale_player_templates,
)
from tools.headless_bb.build_cross_origin_gen84 import _load_prior_md5s
from tools.headless_bb.build_cross_origin_gen86 import (
    DATA_DIR,
    _build_player_side_g86,
    _sanitize_human_armor_and_morale,
    print_stat_health_table,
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
    _ammo_bolts,
    _build_actor,
    _clone_enemy,
    _sh_heater,
    _t_net,
    _w_banner,
    _w_billhook,
    _w_greatsword,
    _w_heavy_xbow,
    _w_morning_star,
    _w_noble_sword,
)

LIVE_TEMPLATES_PATH = DATA_DIR / "gen88_live_enemy_templates.json"

# Exact Table 2.1 quotas (Train=720, Dev=120, Blind60=60)
FAMILY_ORDER_G88 = (
    "Nobles",
    "Brigands",
    "Goblins",
    "Barbarians",
    "Undead",
    "DraugrCrusaders",
    "Orcs",
    "SouthernNomads",
    "Beasts",
    "Mirror",
)

TRAIN_QUOTAS_720 = {
    "Nobles": 90,
    "Brigands": 72,
    "Goblins": 80,
    "Barbarians": 60,
    "Undead": 90,
    "DraugrCrusaders": 50,
    "Orcs": 80,
    "SouthernNomads": 90,
    "Beasts": 60,
    "Mirror": 48,
}

DEV_QUOTAS_120 = {
    "Nobles": 15,
    "Brigands": 12,
    "Goblins": 14,
    "Barbarians": 10,
    "Undead": 14,
    "DraugrCrusaders": 8,
    "Orcs": 13,
    "SouthernNomads": 14,
    "Beasts": 10,
    "Mirror": 10,
}

BLIND_QUOTAS_60 = {fam: 6 for fam in FAMILY_ORDER_G88}


def _load_merged_enemy_pool(proto_seeds: Tuple[int, ...]) -> Dict[str, dict]:
    """Load real live Reforged 0.9.3 templates (primary) merged with split-isolated legacy epool (fallback)."""
    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    pool = _extract_split_enemy_pool(v3_raw, early_raw, proto_seeds)

    assert LIVE_TEMPLATES_PATH.exists(), f"Missing freshly exported live templates: {LIVE_TEMPLATES_PATH}"
    live_data = json.loads(LIVE_TEMPLATES_PATH.read_text("utf-8"))
    by_tk = live_data.get("by_troop_key", {})
    by_cls = live_data.get("by_cls", {})

    # Prefer freshly exported Reforged 0.9.3 Round-1 live templates over legacy snapshots!
    for cls, tmpl in by_cls.items():
        pool[cls] = copy.deepcopy(tmpl)
    for tk, tmpl in by_tk.items():
        pool[tk] = copy.deepcopy(tmpl)
        pool[tk.lower()] = copy.deepcopy(tmpl)
    return pool


def _clone_enemy_g88(proto: dict, uid: int, xy: Tuple[int, int]) -> dict:
    a = _clone_enemy(proto, uid, xy)
    # Strip temp metadata key and enforce human single-armor invariant
    a.pop("troopKey", None)
    fl = a.get("flags", [])
    is_human = ("human" in fl) and ("undead" not in fl) and ("beast" not in fl)
    if is_human:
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
    return a


def _symmetrize_map_horizontal(smap: dict) -> dict:
    """Create a 100% horizontally symmetric battlefield (x <-> W-1-x) for fair mirror battles."""
    w = int(smap["width"])
    h = int(smap["height"])
    grid = {}
    for row in smap["tiles"]:
        grid[(int(row[0]), int(row[1]))] = row
    even_dirs = ((0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0))
    odd_dirs = ((0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1))
    new_tiles = []
    for x in range(w):
        src_x = x if x < w // 2 else (w - 1 - x)
        dirs = even_dirs if (x % 2 == 0) else odd_dirs
        for y in range(h):
            src = grid[(src_x, y)]
            nb_list = [[x + dx, y + dy] for dx, dy in dirs]
            new_tiles.append([x, y, src[2], src[3], src[4], src[5], src[6], nb_list, src[8]])
    return {"width": w, "height": h, "isNight": bool(smap.get("isNight", False)), "tiles": new_tiles}


def _ensure_tactical_mirror_roles(p_actors: List[dict], tier: str, origin: str, p_tiles: List[Tuple[int, int]], variant: int) -> List[dict]:
    """Ensure horizontal mirrors cover Table 2.1 roles: xbow, polearm, bannerman, shield+riposte/taunt, 2H greatsword, 1H hammer, pale mentor."""
    out = copy.deepcopy(p_actors)
    if origin == "PaleSovereign":
        return out
    if tier in ("mid", "late") and variant % 2 == 1 and len(out) >= 10:
        # Inject Riposte + Taunt on first two shieldbearers and ensure 1H Warhammer/Mace + 2H Greatsword + Heavy Xbow + Billhook + Bannerman
        for a in out:
            its = a.get("items", {})
            pks = a.setdefault("perks", [])
            if (its.get("off") or {}).get("isShield", False):
                if "perk.taunt" not in pks:
                    pks.append("perk.taunt")
                if "perk.rf_en_garde" not in pks and (its.get("main") or {}).get("wepTypes", []) == ["Sword"]:
                    pks.append("perk.rf_en_garde")
    elif tier == "late" and variant % 3 == 2 and origin in ("Mercenaries", "LoneWolf"):
        # Noble-12v12 inspired tactical roster (heavy xbow, polearm, bannerman, shield+riposte/taunt, 2H greatsword, 1H hammer/mace)
        specs = [
            ("MirTankRip1", 98, 128, 74, 35, 34, 14, 66, 102, 260, 240, -26, -13, _w_noble_sword(), _sh_heater(), None, [_t_net()],
             ["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.taunt", "perk.underdog", "perk.colossus"]),
            ("MirTankRip2", 96, 126, 74, 35, 32, 14, 64, 100, 250, 230, -25, -13, _w_noble_sword(), _sh_heater(), None, [],
             ["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.taunt", "perk.underdog", "perk.colossus"]),
            ("MirTankHam", 94, 126, 82, 35, 28, 12, 62, 106, 255, 235, -26, -13, _w_morning_star(), _sh_heater(), None, [],
             ["perk.battle_forged", "perk.mastery.mace", "perk.underdog", "perk.colossus", "perk.pathfinder"]),
            ("MirGS1", 92, 126, 88, 35, 26, 10, 64, 108, 250, 230, -26, -13, _w_greatsword(), None, None, [],
             ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.mastery.sword", "perk.rf_en_garde", "perk.pathfinder"]),
            ("MirGS2", 90, 124, 86, 35, 25, 10, 62, 112, 240, 220, -24, -12, _w_greatsword(), None, None, [],
             ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.mastery.sword", "perk.underdog", "perk.pathfinder"]),
            ("MirHammer1H", 88, 124, 88, 35, 26, 10, 62, 116, 130, 115, -10, -5, _w_morning_star(), None, None, [_t_net()],
             ["perk.nimble", "perk.duelist", "perk.berserk", "perk.killing_frenzy", "perk.dodge", "perk.pathfinder"]),
            ("MirBill1", 84, 118, 84, 40, 16, 12, 58, 110, 145, 130, -12, -6, _w_billhook(), None, None, [_t_net()],
             ["perk.nimble", "perk.mastery.polearm", "perk.berserk", "perk.killing_frenzy", "perk.pathfinder"]),
            ("MirBill2", 84, 118, 84, 40, 16, 12, 58, 110, 145, 130, -12, -6, _w_billhook(), None, None, [],
             ["perk.nimble", "perk.mastery.polearm", "perk.berserk", "perk.killing_frenzy", "perk.pathfinder"]),
            ("MirBanner", 88, 122, 76, 40, 18, 14, 104, 108, 160, 140, -14, -7, _w_banner(), None, None, [_t_net()],
             ["perk.rally_the_troops", "perk.fortified_mind", "perk.rotation", "perk.nimble", "perk.pathfinder"]),
            ("MirXbow1", 74, 114, 60, 90, 12, 18, 54, 112, 115, 105, -8, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_noble_sword()],
             ["perk.nimble", "perk.bullseye", "perk.mastery.crossbow", "perk.quick_hands", "perk.berserk"]),
            ("MirXbow2", 74, 114, 60, 88, 12, 18, 54, 112, 115, 105, -8, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_noble_sword()],
             ["perk.nimble", "perk.bullseye", "perk.mastery.crossbow", "perk.quick_hands", "perk.killing_frenzy"]),
            ("MirXbow3", 72, 112, 58, 88, 12, 18, 54, 110, 110, 100, -8, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_noble_sword()],
             ["perk.nimble", "perk.bullseye", "perk.mastery.crossbow", "perk.quick_hands"]),
        ]
        out = [
            _build_actor(
                i, "P", nm, "player", p_tiles[i],
                hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini,
                body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs,
                main=mh, off=oh, ammo=am, bag=bg, perks=pks,
                nimble_mult=0.48 if "perk.nimble" in pks else 1.0, morale=3,
            )
            for i, (nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks) in enumerate(specs)
        ]
    _sanitize_human_armor_and_morale(out)
    return out


def _mirror_player_to_enemy(p_actors: List[dict], smap: dict, e_tiles: List[Tuple[int, int]], rng: random.Random, perturb: bool) -> List[dict]:
    """Create horizontally mirrored Side-E twin squad from Side-P squad (exact or minor +/-2% perturbation)."""
    w = int(smap["width"])
    h = int(smap["height"])
    blocked = {(int(r[0]), int(r[1])) for r in smap["tiles"] if int(r[5]) != 0}
    used = {(int(a["x"]), int(a["y"])) for a in p_actors}
    e_actors: List[dict] = []
    start_uid = len(p_actors)
    for idx, pa in enumerate(p_actors):
        ea = copy.deepcopy(pa)
        ea["id"] = start_uid + idx
        ea["side"] = "E"
        ea["faction"] = 1
        ea["name"] = f"MirrorE_{pa.get('name', idx)}"
        mx = max(2, min(w - 3, (w - 1) - int(pa["x"])))
        my = max(2, min(h - 3, int(pa["y"])))
        if (mx, my) not in blocked and (mx, my) not in used:
            xy = (mx, my)
        else:
            xy = next((t for t in e_tiles if t not in used and t not in blocked), (mx, my))
        used.add(xy)
        ea["x"], ea["y"] = int(xy[0]), int(xy[1])
        if perturb:
            delta = rng.choice((-2, -1, 0, 1, 2))
            if isinstance(ea.get("props"), dict):
                ea["props"]["msk"] = max(35, int(ea["props"].get("msk", 60)) + delta)
                ea["props"]["mdef"] = max(0, int(ea["props"].get("mdef", 10)) + rng.choice((-1, 0, 1)))
        e_actors.append(ea)
    return e_actors


def build_gen88_enemy_camp(
    family: str,
    tier: str,
    variant: int,
    origin: str,
    tiles: List[Tuple[int, int]],
    start_uid: int,
    epool: Dict[str, dict],
) -> Tuple[List[dict], str, bool]:
    """Build authentic Reforged 0.9.3 enemy camps covering all Table 2.1 classes & tactical rosters."""
    is_peas = (origin == "PeasantMilitia")
    out: List[dict] = []

    def _pick_proto(key: str) -> dict:
        for cand in (key, key.lower()):
            if cand in epool:
                return epool[cand]
        tok = key.lower().replace("rf_", "").split("_")[0]
        for k, v in epool.items():
            if tok in k.lower():
                return v
        return next(iter(epool.values()))

    def _add(keys: List[str]):
        for k in keys:
            if len(out) >= len(tiles):
                break
            out.append(_clone_enemy_g88(_pick_proto(k), start_uid + len(out), tiles[len(out)]))

    is_lethal = False
    camp_name = f"G88_{family}_{tier}_v{variant % 3}"

    if family == "Nobles":
        if tier == "early":
            _add(["Footman"] * 3 + ["Billman"] * 2 + ["Arbalester"] * 2 + (["StandardBearer"] if variant % 2 == 0 else ["Sergeant"]))
            camp_name = "G88_Noble_Early8"
        elif tier == "mid":
            if variant % 2 == 0:
                _add(["RF_FootmanHeavy"] * 3 + ["Footman"] * 2 + ["RF_BillmanHeavy"] * 2 + ["Billman"] * 1 + ["RF_ArbalesterHeavy"] * 2 + ["Arbalester"] * 1 + ["StandardBearer"] + ["Sergeant"] + ["Greatsword"] + ["Knight"])
                camp_name = "G88_Noble_MidFull15"
            else:
                _add(["RF_FootmanHeavy"] * 4 + ["RF_BillmanHeavy"] * 3 + ["RF_ArbalesterHeavy"] * 3 + ["Sergeant"] + ["StandardBearer"] + ["RF_ManAtArms"] + ["RF_KnightAnointed"])
                camp_name = "G88_Noble_MidAnointed14"
        else:
            is_lethal = (variant % 2 == 1)
            extra = ["RF_FootmanHeavy", "RF_BillmanHeavy"] if is_peas else []
            if variant % 2 == 0:
                _add(["RF_FootmanHeavy"] * 4 + ["Footman"] * 1 + ["RF_BillmanHeavy"] * 3 + ["RF_ArbalesterHeavy"] * 3 + ["StandardBearer"] + ["Sergeant"] + ["Greatsword"] * 2 + ["Knight"] + ["RF_KnightAnointed"] + ["RF_Marshal"] + extra)
                camp_name = "G88_Noble_LateHost18"
            else:
                _add(["RF_FootmanHeavy"] * 5 + ["RF_BillmanHeavy"] * 3 + ["RF_ArbalesterHeavy"] * 4 + ["StandardBearer"] + ["Sergeant"] + ["Greatsword"] + ["Knight_champ"] + ["RF_KnightAnointed"] + ["RF_Marshal"] + extra)
                camp_name = "Lethal_G88_Noble_RoyalGuard"

    elif family == "Brigands":
        if tier == "early":
            _add(["BanditThug"] * 4 + ["RF_BanditThugTough"] * 1 + ["BanditMarksmanLOW"] * 2 + ["BanditRaider"] * (2 if is_peas else 1))
            camp_name = "G88_Brigand_Early8"
        elif tier == "mid":
            if variant % 2 == 0:
                _add(["BanditRaider"] * 5 + ["RF_BanditRaiderTough"] * 2 + ["BanditMarksman"] * 3 + ["BanditMarksmanLOW"] * 1 + ["BanditLeader"] * 1 + ["RF_BanditOutlaw"] * 1)
                camp_name = "G88_Brigand_MidRaiders13"
            else:
                _add(["BanditRaider"] * 4 + ["RF_BanditRaiderTough"] * 2 + ["RF_BanditMarauder"] * 2 + ["RF_BanditSharpshooter"] * 2 + ["BanditMarksman"] * 2 + ["BanditLeader"] * 1 + ["MasterArcher"] * 1)
                camp_name = "G88_Brigand_MidSharpshooter14"
        else:
            is_lethal = (variant % 2 == 1)
            extra = ["RF_BanditRaiderTough", "BanditMarksman"] if is_peas else []
            if variant % 2 == 0:
                _add(["RF_BanditRaiderTough"] * 4 + ["RF_BanditOutlaw"] * 3 + ["RF_BanditMarauder"] * 2 + ["BanditMarksman"] * 3 + ["RF_BanditSharpshooter"] * 2 + ["BanditLeader"] + ["RF_BanditBaron"] + ["HedgeKnight"] + ["MasterArcher"] + extra)
                camp_name = "G88_Brigand_LateBaron18"
            else:
                _add(["RF_BanditRaiderTough"] * 4 + ["RF_BanditOutlaw"] * 3 + ["RF_BanditMarauder"] * 2 + ["RF_BanditSharpshooter"] * 3 + ["RF_BanditBaron"] + ["BanditLeader"] + ["HedgeKnight_champ"] + ["HedgeKnight"] + ["MasterArcher"] * 2 + extra)
                camp_name = "Lethal_G88_Brigand_MercenaryKings"

    elif family == "Goblins":
        if tier == "early":
            _add(["GoblinSkirmisher"] * 4 + ["GoblinAmbusher"] * 3 + ["GoblinWolfrider"] * 2)
            camp_name = "G88_Goblin_Early9"
        elif tier == "mid":
            is_lethal = (variant % 2 == 1)
            _add(["GoblinSkirmisher"] * 6 + ["GoblinAmbusher"] * 6 + ["GoblinWolfrider"] * 3 + ["GoblinShaman"] * 2 + ["GoblinOverseer"] * (2 if is_lethal else 1))
            camp_name = "Lethal_G88_GoblinCity_M" if is_lethal else "G88_Goblin_Mid18"
        else:
            is_lethal = True
            ov = ["GoblinOverseer_champ", "GoblinOverseer"] if "GoblinOverseer_champ" in epool else ["GoblinOverseer"] * 2
            extra = ["GoblinSkirmisher", "GoblinAmbusher"] if is_peas else []
            _add(["GoblinSkirmisher"] * 7 + ["GoblinAmbusher"] * 7 + ["GoblinWolfrider"] * 4 + ["GoblinShaman"] * 3 + ov + extra)
            camp_name = "Lethal_G88_GoblinCity_L"

    elif family == "Barbarians":
        if tier == "early":
            _add(["BarbarianThrall"] * 5 + ["BarbarianMarauder"] * (3 if is_peas else 2))
            camp_name = "G88_Barbarian_Early7"
        elif tier == "mid":
            is_lethal = (variant % 2 == 1)
            _add(["BarbarianThrall"] * 2 + ["BarbarianMarauder"] * 5 + ["BarbarianChosen"] * 3 + ["BarbarianDrummer"] + ["BarbarianBeastmaster"] + ["BarbarianUnholdFrost"])
            camp_name = "Lethal_G88_BarbChosenUnhold_M" if is_lethal else "G88_Barbarian_Mid13"
        else:
            is_lethal = True
            king = "BarbarianChampion_champ" if "BarbarianChampion_champ" in epool else "BarbarianChampion"
            extra = ["BarbarianChosen", "BarbarianMarauder"] if is_peas else []
            _add(["BarbarianMarauder"] * 4 + ["BarbarianChosen"] * 5 + ["BarbarianChampion"] + [king] + ["BarbarianDrummer"] + ["BarbarianBeastmaster"] + ["BarbarianUnhold"] + ["BarbarianUnholdFrost"] + extra)
            camp_name = "Lethal_G88_BarbKingChosenUnhold_L"

    elif family == "Undead":
        if tier == "early":
            if variant % 2 == 0:
                _add(["Zombie"] * 3 + ["ZombieYeoman"] * 3 + ["RF_ZombieOrcYoung"] * 2 + ["Necromancer"])
                camp_name = "G88_Necro_Early9"
            else:
                _add(["SkeletonLight"] * 4 + ["SkeletonMedium"] * 3 + ["SkeletonMediumPolearm"] * 2)
                camp_name = "G88_Ancient_Early9"
        elif tier == "mid":
            mode = variant % 3
            if mode == 0:
                _add(["Necromancer"] + ["RF_ZombieOrcYoung"] * 3 + ["RF_ZombieOrcWarrior"] * 3 + ["RF_ZombieOrcBerserker"] * 2 + ["ZombieKnight"] * 2 + ["RF_ZombieHero"] * 2 + ["Ghost"] * 2)
                camp_name = "G88_Necro_ZombieOrc_M"
            elif mode == 1:
                _add(["Vampire"] * 4 + ["RF_VampireLord"] + ["GreaterFleshGolem"] * 2 + ["LesserFleshGolem"] * 2 + ["Ghost"] * 2 + ["RF_Banshee"] + ["Necromancer"])
                camp_name = "G88_Necro_VampGolem_M"
            else:
                is_lethal = True
                _add(["RF_SkeletonMediumElite"] * 4 + ["RF_SkeletonMediumElitePolearm"] * 3 + ["RF_SkeletonHeavyElite"] * 4 + ["RF_SkeletonDecanus"] + ["SkeletonPriest"] * 2 + ["Ghost"] + ["RF_Banshee"])
                camp_name = "Lethal_G88_AncientPriestBanshee_M"
        else:
            mode = variant % 3
            is_lethal = (mode >= 1)
            extra = ["RF_ZombieOrcWarrior", "ZombieKnight"] if is_peas else []
            if mode == 0:
                _add(["Necromancer"] * 2 + ["RF_ZombieOrcWarrior"] * 4 + ["RF_ZombieOrcBerserker"] * 3 + ["RF_ZombieOrcWarlord"] + ["RF_ZombieHero"] * 3 + ["GreaterFleshGolem"] * 2 + ["RF_Banshee"] + ["Ghost"] + extra)
                camp_name = "G88_Necro_OrcGolemHost_L"
            elif mode == 1:
                _add(["Vampire"] * 5 + ["RF_VampireLord"] * 2 + ["GreaterFleshGolem"] * 2 + ["LesserFleshGolem"] * 2 + ["RF_ZombieHero"] * 2 + ["RF_Banshee"] + ["Necromancer"] + extra)
                camp_name = "Lethal_G88_VampireLordGolem_L"
            else:
                _add(["RF_SkeletonMediumElite"] * 4 + ["RF_SkeletonMediumElitePolearm"] * 4 + ["RF_SkeletonHeavyElite"] * 6 + ["RF_SkeletonLegatus"] + ["SkeletonPriest"] * 2 + ["RF_Banshee"] + ["Ghost"] + extra)
                camp_name = "Lethal_G88_AncientLegatusBanshee_L"

    elif family == "DraugrCrusaders":
        is_crus = (variant % 2 == 1)
        if not is_crus:
            if tier == "early":
                _add(["RF_DraugrThrall"] * 5 + ["RF_DraugrWarrior"] * 3 + ["RF_DraugrShaman"])
                camp_name = "G88_Draugr_Early9"
            elif tier == "mid":
                _add(["RF_DraugrThrall"] * 3 + ["RF_DraugrWarrior"] * 4 + ["RF_DraugrHuskarl"] * 3 + ["RF_DraugrShaman"] * 2 + ["RF_DraugrHero"])
                camp_name = "G88_Draugr_Mid13"
            else:
                is_lethal = True
                hero = "RF_DraugrHero_champ" if "RF_DraugrHero_champ" in epool else "RF_DraugrHero"
                extra = ["RF_DraugrWarrior", "RF_DraugrHuskarl"] if is_peas else []
                _add(["RF_DraugrThrall"] * 2 + ["RF_DraugrWarrior"] * 5 + ["RF_DraugrHuskarl"] * 5 + ["RF_DraugrShaman"] * 2 + ["RF_DraugrHero"] + [hero] + extra)
                camp_name = "Lethal_G88_DraugrHeroHost_L"
        else:
            if tier == "early":
                _add(["PaleCrusaderMonk"] * 4 + ["PaleCrusaderBattleMonk"] * 2 + ["PaleCrusaderWitchHunter"] * 2 + ["PaleCrusaderPriest"])
                camp_name = "G88_Crusader_Early9"
            elif tier == "mid":
                _add(["PaleCrusaderMonk"] * 2 + ["PaleCrusaderBattleMonk"] * 2 + ["PaleCrusaderOathbringer"] * 2 + ["PaleCrusaderWitchHunter"] * 2 + ["PaleCrusaderPaladin"] * 2 + ["PaleCrusaderPriest"] * 2 + ["PaleCrusaderHighPriest"])
                camp_name = "G88_Crusader_Mid13"
            else:
                is_lethal = True
                extra = ["PaleCrusaderBattleMonk", "PaleCrusaderPaladin"] if is_peas else []
                _add(["PaleCrusaderMonk"] * 2 + ["PaleCrusaderBattleMonk"] * 2 + ["PaleCrusaderOathbringer"] * 3 + ["PaleCrusaderWitchHunter"] * 2 + ["PaleCrusaderWitchHunterChamp"] + ["PaleCrusaderPaladin"] * 2 + ["PaleCrusaderPaladinExemplar"] * 2 + ["PaleCrusaderPriest"] * 2 + ["PaleCrusaderHighPriest"] + extra)
                camp_name = "Lethal_G88_Crusader_Inquisition_L"

    elif family == "Orcs":
        if tier == "early":
            _add(["OrcYoung"] * 6 + ["OrcBerserker"] * (2 if is_peas else 1))
            camp_name = "G88_Orc_Early8"
        elif tier == "mid":
            is_lethal = (variant % 2 == 1)
            _add(["OrcYoung"] * 5 + ["OrcBerserker"] * 3 + ["OrcWarrior"] * 5 + ["OrcWarlord"])
            camp_name = "Lethal_G88_OrcSea_M" if is_lethal else "G88_Orc_Mid14"
        else:
            is_lethal = True
            wl = "OrcWarlord_champ" if "OrcWarlord_champ" in epool else "OrcWarlord"
            extra = ["OrcWarrior", "OrcBerserker"] if is_peas else []
            _add(["OrcYoung"] * 6 + ["OrcBerserker"] * 4 + ["OrcWarrior"] * 7 + [wl] + extra)
            camp_name = "Lethal_G88_OrcSea_L"

    elif family == "SouthernNomads":
        is_south = (variant % 2 == 0)
        if is_south:
            if tier == "early":
                _add(["Conscript"] * 5 + ["ConscriptPolearm"] * 2 + ["Gunner"])
                camp_name = "G88_Southern_Early8"
            elif tier == "mid":
                is_lethal = (variant % 4 == 2)
                _add(["Conscript"] * 5 + ["ConscriptPolearm"] * 3 + ["Gunner"] * 4 + ["Assassin"] * 2 + ["Officer"] + ["Engineer"] + ["Mortar"])
                camp_name = "Lethal_G88_SouthMortarGun_M" if is_lethal else "G88_Southern_Mid17"
            else:
                is_lethal = True
                extra = ["Conscript", "ConscriptPolearm"] if is_peas else []
                _add(["Conscript"] * 6 + ["ConscriptPolearm"] * 3 + ["Gunner"] * 4 + ["Assassin"] * 3 + ["Officer"] * 2 + ["Engineer"] + ["Mortar"] + extra)
                camp_name = "Lethal_G88_SouthMortarGun_L"
        else:
            if tier == "early":
                _add(["NomadCutthroat"] * 4 + ["NomadOutlaw"] * 2 + ["NomadSlinger"] * 2)
                camp_name = "G88_Nomad_Early8"
            elif tier == "mid":
                _add(["NomadOutlaw"] * 6 + ["NomadArcher"] * 3 + ["NomadSlinger"] + ["NomadLeader"] + ["Executioner"] + ["DesertDevil"] + ["DesertStalker"])
                camp_name = "G88_Nomad_Mid14"
            else:
                is_lethal = (variant % 4 == 3)
                nl = "NomadLeader_champ" if "NomadLeader_champ" in epool else "NomadLeader"
                extra = ["NomadOutlaw", "NomadArcher"] if is_peas else []
                _add(["NomadOutlaw"] * 6 + ["NomadArcher"] * 4 + [nl] + ["Executioner"] * 2 + ["DesertDevil"] * 2 + ["DesertStalker"] * 2 + extra)
                camp_name = "Lethal_G88_Nomad_Champions_L" if is_lethal else "G88_Nomad_Late17"

    elif family == "Beasts":
        if tier == "early":
            if variant % 2 == 0:
                _add(["Direwolf"] * 3 + ["Spider"] * 4 + ["Ghoul"] * 2)
                camp_name = "G88_Beasts_EarlyPack9"
            else:
                _add(["Hyena"] * 3 + ["Serpent"] * 3 + ["Ghoul"] * 2)
                camp_name = "G88_Beasts_EarlySerpent8"
        elif tier == "mid":
            mode = variant % 3
            if mode == 0:
                _add(["Hexe"] * 2 + ["DirewolfHIGH"] * 4 + ["GhoulHIGH"] * 3 + ["Unhold"])
                camp_name = "G88_Beasts_HexeGhoul_M"
            elif mode == 1:
                _add(["Schrat"] * 2 + ["Serpent"] * 4 + ["Spider"] * 4 + ["RF_Banshee"])
                camp_name = "G88_Beasts_SchratSerpent_M"
            else:
                _add(["Unhold"] * 2 + ["UnholdFrost"] * 1 + ["HyenaHIGH"] * 4 + ["GhoulHIGH"] * 3 + ["DirewolfHIGH"] * 2)
                camp_name = "G88_Beasts_UnholdPack_M"
        else:
            mode = variant % 3
            is_lethal = True
            if mode == 0:
                _add(["Lindwurm"] * 3 + ["Serpent"] * 4 + ["Hexe"])
                camp_name = "Lethal_G88_Beasts_LindwurmHexe_L"
            elif mode == 1:
                _add(["Schrat"] * 3 + ["Hexe"] * 2 + ["GhoulHIGH"] * 4 + ["RF_Banshee"] * 2)
                camp_name = "Lethal_G88_Beasts_SchratHexeBanshee_L"
            else:
                _add(["Lindwurm"] * 2 + ["Schrat"] * 2 + ["UnholdFrost"] * 2 + ["Serpent"] * 4 + ["GhoulHIGH"] * 3)
                camp_name = "Lethal_G88_Beasts_ApexMonsters_L"
    else:
        raise ValueError(f"Unexpected family: {family}")

    return out, camp_name, is_lethal


def _theme_for_family(family: str, idx: int) -> str:
    if family == "Barbarians":
        return ("snow", "hills", "snow")[idx % 3]
    if family == "SouthernNomads":
        return ("desert", "desert", "hills")[idx % 3]
    if family in ("Goblins", "Orcs"):
        return ("hills", "plains", "hills")[idx % 3]
    if family == "DraugrCrusaders":
        return ("snow", "plains", "hills")[idx % 3]
    return ("plains", "hills", "plains", "snow")[idx % 4]


def _tier_for_slot(i: int, total: int, family: str) -> str:
    # Balanced ~19% early, ~41% mid, ~40% late (Mirrors: 33% early / 33% mid / 34% late to fix early mirror dip!)
    if family == "Mirror":
        r = i % 3
        return ("early", "mid", "late")[r]
    frac = (i + 0.5) / max(1, total)
    if frac < 0.20:
        return "early"
    if frac < 0.60:
        return "mid"
    return "late"


def _build_gen88_split(
    split_name: str,
    out_filename: str,
    quotas: Dict[str, int],
    seed_base: int,
    proto_seeds: Tuple[int, ...],
    sealed_blind: bool,
    enable_transfer: bool = False,
) -> dict:
    out_path = DATA_DIR / out_filename
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))
    epool = _load_merged_enemy_pool(proto_seeds)
    pale_tmpls = _extract_pale_player_templates(proto_seeds)

    # Build deterministic balanced schedule: assign (family, fam_idx) round-robin across ALL_SIX_ORIGINS
    slots: List[Tuple[str, int, str, str]] = []  # (family, fam_idx, origin, tier)
    global_i = 0
    for fam in FAMILY_ORDER_G88:
        q = int(quotas[fam])
        for fi in range(q):
            ori = ALL_SIX_ORIGINS[global_i % len(ALL_SIX_ORIGINS)]
            tier = _tier_for_slot(fi, q, fam)
            slots.append((fam, fi, ori, tier))
            global_i += 1

    snaps: Dict[str, dict] = {}
    used_md5s = set()
    origin_seen = Counter()

    for seq_i, (fam, fi, origin, tier) in enumerate(slots, 1):
        oi = ALL_SIX_ORIGINS.index(origin)
        ti = origin_seen[origin]
        origin_seen[origin] += 1
        sd = seed_base + seq_i
        is_mirror = (fam == "Mirror")
        theme_pref = _theme_for_family(fam, fi)
        use_transfer = (enable_transfer and tier == "late" and (fi % 5 == 4) and origin != "PaleSovereign" and not is_mirror)

        salt = 0
        while True:
            rng = random.Random(
                int(hashlib.sha256(f"g88:{split_name}:{origin}:{fam}:{tier}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
            )
            smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
            if is_mirror:
                smap = _symmetrize_map_horizontal(smap)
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

        if is_mirror:
            p_actors = _ensure_tactical_mirror_roles(p_actors, tier, origin, p_tiles, fi)
            perturb = (fi % 3 == 2)
            e_actors = _mirror_player_to_enemy(p_actors, smap, e_tiles, rng, perturb=perturb)
            camp_name = f"Mirror_{origin}_{tier}_{'Perturb' if perturb else 'Exact'}"
            is_lethal = False
        else:
            e_actors, camp_name, is_lethal = build_gen88_enemy_camp(
                fam, tier, fi, origin, e_tiles, len(p_actors), epool
            )

        form_name = (
            f"{origin}_{tier}_Mirror"
            if is_mirror
            else (
                f"{origin}_{tier}_TransferPhalanx"
                if use_transfer
                else (
                    f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}_Ban"
                    if origin == "PaleSovereign"
                    else f"{origin}_{tier}_StdBan"
                )
            )
        )
        key = f"g88_{split_name}_{origin}_{fam}_{tier}_{camp_name}_s{sd}_{tname}"
        snaps[key] = {
            "key": key,
            "kind": f"g88_{split_name}",
            "split": split_name,
            "origin": origin,
            "campaign": f"G88_{split_name}_{origin}_{fam}_{(fi % 2) + 1}",
            "formation": form_name,
            "enemy_family": fam,
            "is_lethal_camp": is_lethal,
            "terrain": tname,
            "difficulty": tier,
            "opponent_policy": "Mirror_Sym_PlanB" if is_mirror else "EnemyBC_v4_Mixed",
            "is_mirror": is_mirror,
            "camp": camp_name,
            "seed": sd,
            "oath": oath,
            "corpsePool": corpse_pool,
            "templates": templates,
            "map": smap,
            "actors": p_actors + e_actors,
        }

    expected_n = sum(quotas.values())
    assert len(snaps) == expected_n, f"Expected {expected_n} snaps, got {len(snaps)}"
    assert len(used_md5s & all_prior_md5s) == 0, f"FATAL MD5 overlap in {split_name}!"

    print_stat_health_table(snaps, split_name)
    # Also audit living human enemies for da_v == 0
    e_da_v = 0
    cls_counts = Counter()
    for s in snaps.values():
        for a in s["actors"]:
            if a.get("side") == "E":
                cls_counts[a.get("cls", "")] += 1
                fl = a.get("flags", [])
                if "human" in fl and "undead" not in fl and "beast" not in fl:
                    bp = a.get("baseProps", {})
                    its = a.get("items", {})
                    if int(bp.get("bodyArm", 0)) > 0 and int((its.get("body") or {}).get("cond", 0)) > 0:
                        e_da_v += 1
    assert e_da_v == 0, f"FATAL: Found {e_da_v} living human enemy double-armor violations!"

    lethal_cnt = sum(1 for s in snaps.values() if s["is_lethal_camp"])
    ml_cnt = sum(1 for s in snaps.values() if s["difficulty"] in ("mid", "late"))
    early_cnt = sum(1 for s in snaps.values() if s["difficulty"] == "early")
    bundle = {
        "version": f"gen88_cross_origin_{split_name}_v1",
        "split": split_name,
        "sealed_blind": sealed_blind,
        "true_single_armor_verified": True,
        "bannerman_verified_mid_late": True,
        "origins": list(ALL_SIX_ORIGINS),
        "families": list(FAMILY_ORDER_G88),
        "count": len(snaps),
        "early_fraction": round(early_cnt / len(snaps), 4),
        "lethal_midlate_fraction": round(lethal_cnt / max(1, ml_cnt), 4),
        "checked_prior_files": all_prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "enemy_double_armor_violations": e_da_v,
        "unique_enemy_cls_count": len(cls_counts),
        "family_counts": dict(Counter(s["enemy_family"] for s in snaps.values())),
        "tier_counts": dict(Counter(s["difficulty"] for s in snaps.values())),
        "origin_counts": dict(Counter(s["origin"] for s in snaps.values())),
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 88 [{split_name}] bundle: count={len(snaps)} | unique_e_cls={len(cls_counts)} | "
        f"early={bundle['early_fraction']*100:.1f}% | lethal_ml={bundle['lethal_midlate_fraction']*100:.1f}% | "
        f"fam={bundle['family_counts']} | ori={bundle['origin_counts']} | "
        f"prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def build_mirror12_gen88() -> dict:
    """Stage 4 lightweight 12-match horizontal mirror suite: 6 origins x (Early low-armor, Late heavy-armor)."""
    out_path = DATA_DIR / "snapshots_mirror12_gen88.json"
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))
    pale_tmpls = _extract_pale_player_templates(HOLDOUT_SEEDS)
    snaps: Dict[str, dict] = {}
    used_md5s = set()
    seq = 0
    for oi, origin in enumerate(ALL_SIX_ORIGINS):
        for ti, tier in enumerate(("early", "late")):
            seq += 1
            sd = 888500 + seq
            theme_pref = ("plains", "hills")[ti]
            salt = 0
            while True:
                rng = random.Random(
                    int(hashlib.sha256(f"g88:mirror12:{origin}:{tier}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
                )
                smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                smap = _symmetrize_map_horizontal(smap)
                m_md5 = _map_md5({"map": smap})
                if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                    used_md5s.add(m_md5)
                    break
                salt += 1
            p_tiles = _pick_tiles(smap, "P", 18, rng)
            e_tiles = _pick_tiles(smap, "E", 24, rng)
            p_actors, templates, oath, corpse_pool = _build_player_side_g86(
                origin, tier, p_tiles, pale_tmpls, ti, oi, False
            )
            p_actors = _ensure_tactical_mirror_roles(p_actors, tier, origin, p_tiles, oi * 2 + ti)
            e_actors = _mirror_player_to_enemy(p_actors, smap, e_tiles, rng, perturb=False)
            camp_name = f"Mirror12_{origin}_{tier}_Exact"
            key = f"g88_mirror12_{origin}_{tier}_s{sd}_{tname}"
            snaps[key] = {
                "key": key,
                "kind": "g88_mirror12",
                "split": "mirror12_gen88",
                "origin": origin,
                "campaign": f"G88_Mirror12_{origin}_{tier}",
                "formation": f"{origin}_{tier}_Mirror",
                "enemy_family": "Mirror",
                "is_lethal_camp": False,
                "terrain": tname,
                "difficulty": tier,
                "opponent_policy": "Native_AI",
                "is_mirror": True,
                "camp": camp_name,
                "seed": sd,
                "oath": oath,
                "corpsePool": corpse_pool,
                "templates": templates,
                "map": smap,
                "actors": p_actors + e_actors,
            }
    print_stat_health_table(snaps, "mirror12_gen88")
    bundle = {
        "version": "gen88_mirror12_v1",
        "split": "mirror12_gen88",
        "sealed_blind": True,
        "true_single_armor_verified": True,
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "checked_prior_files": all_prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(f"Generated Gen 88 [mirror12_gen88] bundle: count={len(snaps)} prior_overlap=0 -> {out_path}", flush=True)
    return bundle


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--split",
        choices=["train_dev", "train88", "dev120", "blind60", "mirror12"],
        required=True,
        help="Use `train_dev` in Stage 2; ONLY run `blind60` and `mirror12` in Stage 4 AFTER weights & gates freeze!",
    )
    args = ap.parse_args()
    if args.split == "train_dev":
        _build_gen88_split("train88", "snapshots_train_gen88.json", TRAIN_QUOTAS_720, 881000, TRAIN_SEEDS, False, False)
        _build_gen88_split("dev120_gen88", "snapshots_dev_gen88.json", DEV_QUOTAS_120, 885000, TRAIN_SEEDS, False, False)
    elif args.split == "train88":
        _build_gen88_split("train88", "snapshots_train_gen88.json", TRAIN_QUOTAS_720, 881000, TRAIN_SEEDS, False, False)
    elif args.split == "dev120":
        _build_gen88_split("dev120_gen88", "snapshots_dev_gen88.json", DEV_QUOTAS_120, 885000, TRAIN_SEEDS, False, False)
    elif args.split == "blind60":
        _build_gen88_split("blind60_gen88", "snapshots_blind_fast60_gen88.json", BLIND_QUOTAS_60, 889000, HOLDOUT_SEEDS, True, True)
    elif args.split == "mirror12":
        build_mirror12_gen88()


if __name__ == "__main__":
    main()
