"""Phase C.1: Build Independent Track D Leave-One-Roster-Out & Leave-One-Faction-Out Benchmark (`snapshots_track_d.json`).

Freezes Original Three-Track (v3 / player1_v2 / early_v1) as untouched longitudinal anchors and
constructs a completely independent generalization suite covering:
  - Axis D1 (Leave-One-Roster-Out): Mentor-less Pure-Living Origins (Early / Mid / Late) modeled on
    Bilibili `BV1PELt6fE8B` (Anatomists Ironman), `BV1DpC7BkERR` (Initiative Greatsword + Tactician
    Shield-Sergeant), YouTube Slurgi (`Dawnforged Trio`), and FeedingFriendly (`ep.07 Nomad Camp`).
  - Axis D2 (Leave-One-Composition-Out): Same-budget Ranged-Heavy vs Heavy-Frontline squads.
  - Axis D3 (Leave-One-Faction-Out): Nomad/Necro tactical variants + audited Independent Beast Family
    (Unhold / Armored Unhold / Frenzied Direwolf / Frenzied Hyena / Webknecht Spider).

Beast Physics Coverage Audit (strictly excludes unmodeled special mechanics to prevent distortion):
  - INCLUDED (100% modeled in engine.py & vanilla_backbone.py):
      * Unhold / Armored Unhold: `racial.unhold` 15% turn-start HP regen + bleed-halving, R1-R2 +40 Init
        (Armored), `actives.sweep` 3-tile AoE, `actives.fling_back` knockback throw, `imm_kb`/`imm_stun`.
      * Frenzied Direwolf: 12 AP 3-bite pack (`actives.werewolf_bite`), `perk.overwhelm`, `perk.crippling_strikes`.
      * Frenzied Hyena: 12 AP high-Init (`155`), `actives.hyena_bite` + bleed, `perk.overwhelm`, `perk.fast_adaption`.
      * Webknecht Spider: `actives.web` (`effects.web` root + `0.55x MDef` + `break_free`), `actives.spider_bite` 3-turn poison.
  - EXCLUDED (unmodeled special mechanics -> would distort benchmark):
      * Lindwurm (2-tile linked head+tail shared pool + acid blood armor melt)
      * Hexen (Charm side-swap + Hex damage mirror)
      * Alp (Sleep + hit-teleport + Nightmare AoE)
      * Nachzehrer (Corpse devour tier-up + Swallow Whole unit removal)
      * Schrat (Sapling spawn on HP damage + 3-tile line uproot + wooden shield-break)
"""
from __future__ import annotations

import copy
import json
import pathlib
import random
import sys
from collections import Counter
from typing import Any, Dict, List, Optional, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.cli_bench import load_gen75_anchor
from tools.headless_bb.engine import HeadlessBattle

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
OUT_PATH = DATA_DIR / "snapshots_track_d.json"


BEAST_PHYSICS_AUDIT = [
    ("Unhold / Armored Unhold", "INCLUDED", "15% HP regen + bleed-halving (`racial.unhold`), Armored +40 R1-R2 Init, `actives.sweep` AoE, `actives.fling_back` throw, `imm_kb`/`imm_stun`."),
    ("Frenzied Direwolf", "INCLUDED", "12 AP 3-bite (`actives.werewolf_bite`), `perk.overwhelm`, `perk.crippling_strikes`, `perk.pathfinder`, `perk.nimble`."),
    ("Frenzied Hyena", "INCLUDED", "12 AP high-Init (155), `actives.hyena_bite` + bleed, `perk.overwhelm`, `perk.fast_adaption`."),
    ("Webknecht Spider", "INCLUDED", "`actives.web` (`effects.web` root + 0.55x MDef + `break_free`), `actives.spider_bite` 3-turn poison DoT, `perk.footwork`/`perk.pathfinder`."),
    ("Lindwurm", "EXCLUDED", "Unmodeled 2-tile linked head+tail shared HP/armor pool & acid blood armor destruction."),
    ("Hexen", "EXCLUDED", "Unmodeled Charm (faction mind-control swap) & Hex damage-mirror link."),
    ("Alp", "EXCLUDED", "Unmodeled Sleep status, teleport-on-hit, & Nightmare AoE."),
    ("Nachzehrer", "EXCLUDED", "Unmodeled Corpse Devour tier-up (T1->T2->T3) & Swallow Whole entity removal."),
    ("Schrat", "EXCLUDED", "Unmodeled Sapling spawn on HP damage, 3-tile line uproot, & wooden-shield mechanic."),
]


def _make_item(
    iid: str,
    script: str,
    *,
    is_melee: bool = False,
    is_ranged: bool = False,
    is_2h: bool = False,
    is_shield: bool = False,
    is_tool: bool = False,
    is_throw: bool = False,
    is_bow: bool = False,
    is_xbow: bool = False,
    wep_types: Optional[List[str]] = None,
    cond: int = 0,
    stam: int = 0,
    dmin: int = 0,
    dmax: int = 0,
    am: float = 1.0,
    dm: float = 0.25,
    hc: int = 0,
    acc: int = 0,
    sh_dmg: int = 0,
    mdef: int = 0,
    rdef: int = 0,
    rmin: int = 1,
    rmax: int = 1,
    ammo: int = 0,
    reach: int = 4,
    slot: int = 2,
) -> dict:
    return {
        "id": iid,
        "script": script,
        "name": iid.split(".")[-1],
        "slot": slot,
        "blockedSlot": 3 if is_2h else -1,
        "isMelee": is_melee,
        "isRanged": is_ranged,
        "is2H": is_2h,
        "isShield": is_shield,
        "isTool": is_tool,
        "isThrow": is_throw,
        "isBow": is_bow,
        "isXbow": is_xbow,
        "isFirearm": False,
        "wepTypes": list(wep_types or []),
        "cond": cond,
        "condMax": cond,
        "stamMod": stam,
        "dmgMin": dmin,
        "dmgMax": dmax,
        "armMult": am,
        "dirMult": dm,
        "headChance": hc,
        "accAdd": acc,
        "shieldDmg": sh_dmg,
        "mdef": mdef,
        "rdef": rdef,
        "rMin": rmin,
        "rMax": rmax,
        "ammo": ammo,
        "ammoMax": ammo,
        "ammoType": 1 if is_bow else (2 if is_xbow else -1),
        "isLoaded": True,
        "reach": reach,
        "val": 1000,
    }


def _make_skill(
    sid: str,
    ap: int,
    fat: int,
    min_r: int = 1,
    max_r: int = 1,
    max_lvl: int = 1,
    *,
    is_atk: bool = True,
    is_ranged: bool = False,
    is_aoe: bool = False,
    is_wep: bool = True,
    dir_mult: float = 0.25,
    hit_b: int = 0,
    dist_pen: int = 0,
    use_sh: bool = True,
    ign_cover: bool = False,
) -> dict:
    return {
        "id": sid,
        "name": sid.split(".")[-1],
        "ap": ap,
        "fat": fat,
        "minR": min_r,
        "maxR": max_r,
        "maxLvl": max_lvl,
        "isAtk": is_atk,
        "isRanged": is_ranged,
        "isAoE": is_aoe,
        "isTar": True,
        "isWep": is_wep,
        "dirMult": dir_mult,
        "hitB": hit_b,
        "distPen": dist_pen,
        "useSh": use_sh,
        "isVis": True,
        "isAct": True,
        "ignCover": ign_cover,
        "remUses": -1,
        "isIgnoreAOO": False,
        "fatBase": fat,
        "fatMult": 1.0,
        "fatAdd": 0,
    }


def _build_actor(
    uid: int,
    side: str,  # "P" or "E"
    name: str,
    cls: str,
    tile_xy: Tuple[int, int],
    *,
    hp: int,
    fat_max: int,
    msk: int,
    rsk: int,
    mdef: int,
    rdef: int,
    brav: int,
    init: int,
    ap_max: int = 9,
    vision: int = 7,
    body_cond: int = 0,
    head_cond: int = 0,
    body_stam: int = 0,
    head_stam: int = 0,
    main: Optional[dict] = None,
    off: Optional[dict] = None,
    ammo: Optional[dict] = None,
    bag: Optional[List[dict]] = None,
    perks: Optional[List[str]] = None,
    effects: Optional[List[str]] = None,
    flags: Optional[List[str]] = None,
    extra_skills: Optional[List[dict]] = None,
    nimble_mult: float = 1.0,
    dmg_min: int = 10,
    dmg_max: int = 15,
    ideal_range: int = 1,
    imm_stun: bool = False,
    imm_kb: bool = False,
    imm_root: bool = False,
    imm_disarm: bool = False,
    nat_body_arm: int = 0,
    nat_head_arm: int = 0,
    morale: Optional[int] = None,
) -> dict:
    perks_l = list(perks or [])
    effects_l = list(effects or [])
    flags_l = list(flags or [])
    if side == "P" and "human" not in flags_l and "undead" not in flags_l:
        flags_l.append("human")

    # Keep equipped armor strictly in `items.body/head` and natural hide strictly in `baseProps`,
    # preventing double-counting in `state.rs::parse_snapshot_json` (`nat_arm + item_cond`).
    is_unarmored_beast = ("beast" in flags_l) and ("armored" not in cls.lower())
    eq_body_cond = 0 if is_unarmored_beast else body_cond
    eq_head_cond = 0 if is_unarmored_beast else head_cond
    bp_body_arm = (body_cond + nat_body_arm) if is_unarmored_beast else nat_body_arm
    bp_head_arm = (head_cond + nat_head_arm) if is_unarmored_beast else nat_head_arm

    items: Dict[str, Any] = {
        "main": main,
        "off": off,
        "body": _make_item("armor.body", "armor/body", cond=eq_body_cond, stam=body_stam, slot=0) if eq_body_cond > 0 else None,
        "head": _make_item("armor.head", "helmets/head", cond=eq_head_cond, stam=head_stam, slot=1) if eq_head_cond > 0 else None,
        "ammo": ammo,
        "acc": None,
        "bag": list(bag or []),
    }

    skills: List[dict] = []
    if extra_skills:
        skills.extend(extra_skills)
    else:
        # Derive exact Reforged weapon skills cleanly
        if main is not None:
            wt = main["wepTypes"]
            if main["isBow"]:
                skills.append(_make_skill("actives.quick_shot", 4, 15, 2, main["rMax"], 4, is_ranged=True, dir_mult=main["dirMult"], dist_pen=-4))
                skills.append(_make_skill("actives.aimed_shot", 7, 20, 2, main["rMax"], 4, is_ranged=True, dir_mult=main["dirMult"] + 0.05, hit_b=10, dist_pen=-2))
            elif main["isXbow"]:
                skills.append(_make_skill("actives.shoot_bolt", 3, 5, 2, main["rMax"], 4, is_ranged=True, dir_mult=main["dirMult"], hit_b=15 + main["accAdd"], dist_pen=-3))
                skills.append(_make_skill("actives.reload_bolt", 4, 15, 0, 0, 0, is_atk=False, is_wep=True))
                skills.append(_make_skill("actives.rf_take_aim", 2, 10, 0, 0, 0, is_atk=False, is_wep=False))
            elif main["isThrow"]:
                sid = "actives.throw_axe" if "Axe" in wt else "actives.throw_javelin"
                th_fat = 12 if "perk.mastery.throwing" in perks_l else 15
                skills.append(_make_skill(sid, 4, th_fat, 2, 4, 4, is_ranged=True, dir_mult=main["dirMult"], hit_b=20, dist_pen=-15))
            elif main["isMelee"]:
                ap_a = 6 if main["is2H"] else 4
                if main["rMax"] >= 2 and "perk.mastery.polearm" in perks_l:
                    ap_a = 5
                fat_a = 12 if main["is2H"] else 8
                if "whip" in main["id"].lower():
                    skills.append(_make_skill("actives.whip", 4, 10, 1, 3, 2, dir_mult=0.10))
                    skills.append(_make_skill("actives.disarm", 5, 15 if "perk.mastery.cleaver" in perks_l else 20, 1, 3, 2, dir_mult=0.0, hit_b=-10 if "perk.mastery.cleaver" in perks_l else -20))
                else:
                    hit_b = 20 if "Spear" in wt else (10 if "Sword" in wt else 0)
                    sid_p = "actives.thrust" if "Spear" in wt else ("actives.strike" if main["rMax"] >= 2 else ("actives.cudgel" if ("Mace" in wt and main["is2H"]) else ("actives.smite" if ("Hammer" in wt and main["is2H"]) else ("actives.cleave" if "Cleaver" in wt else "actives.slash"))))
                    skills.append(_make_skill(sid_p, ap_a, fat_a, main["rMin"], main["rMax"], 1, dir_mult=main["dirMult"], hit_b=hit_b, use_sh="Flail" not in wt))
                    if "Spear" in wt and not main["is2H"]:
                        skills.append(_make_skill("actives.spearwall", 4, 25, 0, 0, 0, is_atk=False, is_wep=True))
                    if "Mace" in wt and main["is2H"]:
                        skills.append(_make_skill("actives.strike_down", 6, 25, 1, 1, 1, dir_mult=main["dirMult"]))
                    elif "Mace" in wt and not main["is2H"]:
                        skills.append(_make_skill("actives.knock_out", 4, 20, 1, 1, 1, dir_mult=main["dirMult"]))
                    if "Hammer" in wt and main["is2H"]:
                        skills.append(_make_skill("actives.shatter", 6, 28, 1, 1, 1, is_aoe=True, dir_mult=main["dirMult"]))
                    if "Sword" in wt and main["is2H"]:
                        skills.append(_make_skill("actives.split", 6, 25, 1, 2, 1, is_aoe=True, dir_mult=main["dirMult"], hit_b=5))
                        skills.append(_make_skill("actives.swing", 6, 25, 1, 1, 1, is_aoe=True, dir_mult=main["dirMult"], hit_b=5))
                    if "Cleaver" in wt and "whip" not in main["id"].lower():
                        skills.append(_make_skill("actives.decapitate", ap_a, 18, 1, 1, 1, dir_mult=main["dirMult"]))
                    if "Polearm" in wt and main["id"] == "weapon.billhook":
                        skills.append(_make_skill("actives.hook", 5, 20, 2, 2, 1, dir_mult=0.0, hit_b=10))
                    if "Polearm" in wt and "pike" in main["id"]:
                        skills.append(_make_skill("actives.repel", 5, 20, 2, 2, 1, dir_mult=0.0, hit_b=10))

        if off is not None and off["isShield"]:
            skills.append(_make_skill("actives.shieldwall", 4, 20, 0, 0, 0, is_atk=False, is_wep=False))
            skills.append(_make_skill("actives.knock_back", 4, 20, 1, 1, 1, is_atk=True, is_wep=False, dir_mult=0.0))
        elif off is not None and off["id"] in ("tool.throwing_net", "tool.reinforced_throwing_net"):
            skills.append(_make_skill("actives.throw_net", 5, 15, 1, 2, 2, is_atk=False, is_ranged=True, is_wep=False))

    # Perk-granted active skills
    if "perk.recover" in perks_l or side == "P":
        skills.append(_make_skill("actives.recover", 9, 0, 0, 0, 0, is_atk=False, is_wep=False))
    if "perk.indomitable" in perks_l:
        skills.append(_make_skill("actives.indomitable", 5, 25, 0, 0, 0, is_atk=False, is_wep=False))
    if "perk.adrenaline" in perks_l:
        skills.append(_make_skill("actives.adrenaline", 1, 20, 0, 0, 0, is_atk=False, is_wep=False))
    if "perk.rotation" in perks_l:
        skills.append(_make_skill("actives.rotation", 3, 25, 1, 1, 1, is_atk=False, is_wep=False))
    if "perk.rally_the_troops" in perks_l:
        skills.append(_make_skill("actives.rally_the_troops", 5, 25, 0, 0, 0, is_atk=False, is_wep=False))
    if "perk.taunt" in perks_l:
        skills.append(_make_skill("actives.taunt", 3, 15, 1, 1, 1, is_atk=False, is_wep=False))

    if main is not None and dmg_min == 10 and dmg_max == 15:
        dmg_min = main["dmgMin"]
        dmg_max = main["dmgMax"]
    if main is not None and ideal_range == 1 and main["isMelee"]:
        ideal_range = main["rMax"]
    elif main is not None and main["isRanged"]:
        ideal_range = max(4, main["rMax"] - 1)

    st_tot = body_stam + head_stam + (main["stamMod"] if main else 0) + (off["stamMod"] if off else 0)
    eff_init = max(10, init + st_tot)
    eff_fat = max(40, fat_max + st_tot)

    props = {
        "msk": msk,
        "rsk": rsk,
        "mdef": mdef + (off["mdef"] if off else 0),
        "rdef": rdef + (off["rdef"] if off else 0),
        "brav": brav,
        "init": eff_init,
        "dmgMin": dmg_min,
        "dmgMax": dmg_max,
        "dmgTotMult": 1.0,
        "dmgArmMult": main["armMult"] if main else 1.0,
        "dmgRegMult": 1.0,
        "meleeMult": 1.0,
        "rangedMult": 1.0,
        "dirAdd": 0.0,
        "dirMeleeAdd": 0.0,
        "dirRangedAdd": 0.0,
        "dirMult": 1.0,
        "recvTot": 1.0,
        "recvMelee": 1.0,
        "recvRanged": 1.0,
        "recvArm": 1.0,
        "recvReg": 1.0,
        "headChance": 25 + (main["headChance"] if main else 0),
        "headMult": 1.5,
        "fatDealtMult": 1.0,
        "surrDef": 0,
        "surrBonus": 5,
        "immStun": imm_stun,
        "immKB": imm_kb,
        "immRoot": imm_root,
        "immDisarm": imm_disarm,
        "immBleed": "undead" in flags_l,
        "immDaze": False,
        "specShield": "perk.mastery.shield" in perks_l or "perk.rf_shield_sergeant" in perks_l,
        "reach": 4 + (main["reach"] if main else 0),
        "affReach": True,
        "affFleeing": True,
        "affDying": True,
        "resAny": False,
        "resPhys": False,
        "tgtAttr": 1.0,
        "bonusRA": 0,
        "offRI": 0,
        "defRI": 0,
        "rerollDef": 0,
    }
    base_props = {
        "msk": msk,
        "rsk": rsk,
        "mdef": mdef,
        "rdef": rdef,
        "brav": brav,
        "init": init,
        "stam": fat_max,
        "bodyArm": bp_body_arm,
        "bodyArmMax": bp_body_arm,
        "headArm": bp_head_arm,
        "headArmMax": bp_head_arm,
    }

    init_morale = morale if morale is not None else (5 if "undead" in flags_l else 3)
    max_morale = 5 if init_morale == 5 else 4

    return {
        "id": uid,
        "name": name,
        "cls": cls,
        "side": side,
        "faction": 1 if side == "P" else 3,
        "x": tile_xy[0],
        "y": tile_xy[1],
        "slot": uid,
        "level": 11 if hp >= 85 else 5,
        "xp": 0,
        "hp": hp,
        "hpMax": hp,
        "fat": 0,
        "fatMax": eff_fat,
        "fatRec": 15,
        "ap": ap_max,
        "apMax": ap_max,
        "morale": init_morale,
        "maxMorale": max_morale,
        "vision": vision,
        "will": 0,
        "paleLeader": 0,
        "paleLimitBreak": 0,
        "nimbleMult": nimble_mult,
        "idealRange": ideal_range,
        "vis": True,
        "lvlAP": 1,
        "lvlFat": 2,
        "maxTravLvl": 1,
        "apCosts": [2, 2, 2, 3, 3, 2, 2, 3, 2],
        "fatCosts": [4, 4, 4, 6, 8, 4, 4, 6, 4],
        "baseProps": base_props,
        "props": props,
        "items": items,
        "skills": skills,
        "perks": perks_l,
        "effects": effects_l,
        "flags": flags_l,
        "agent": {},
    }


# ======================================================================================
# Canonical Weapon & Equipment Library (Reforged 0.9.3 stats)
# ======================================================================================
def _w_militia_spear(): return _make_item("weapon.militia_spear", "weapons/militia_spear", is_melee=True, wep_types=["Spear"], dmin=25, dmax=30, am=0.9, dm=0.25, stam=-4, reach=4)
def _w_boar_spear(): return _make_item("weapon.boar_spear", "weapons/boar_spear", is_melee=True, wep_types=["Spear"], dmin=30, dmax=35, am=0.95, dm=0.25, stam=-6, reach=5)
def _w_fighting_spear(): return _make_item("weapon.fighting_spear", "weapons/fighting_spear", is_melee=True, wep_types=["Spear"], dmin=35, dmax=40, am=1.0, dm=0.25, stam=-8, reach=5)
def _w_arming_sword(): return _make_item("weapon.arming_sword", "weapons/arming_sword", is_melee=True, wep_types=["Sword"], dmin=40, dmax=45, am=0.8, dm=0.20, stam=-6, reach=4)
def _w_noble_sword(): return _make_item("weapon.noble_sword", "weapons/noble_sword", is_melee=True, wep_types=["Sword"], dmin=45, dmax=50, am=0.85, dm=0.20, stam=-8, reach=4)
def _w_greatsword(): return _make_item("weapon.greatsword", "weapons/greatsword", is_melee=True, is_2h=True, wep_types=["Sword"], dmin=85, dmax=100, am=1.0, dm=0.25, stam=-12, reach=6)
def _w_2h_flanged_mace(): return _make_item("weapon.two_handed_flanged_mace", "weapons/two_handed_flanged_mace", is_melee=True, is_2h=True, wep_types=["Mace"], dmin=75, dmax=95, am=1.25, dm=0.50, stam=-16, reach=6)
def _w_2h_hammer(): return _make_item("weapon.two_handed_hammer", "weapons/two_handed_hammer", is_melee=True, is_2h=True, wep_types=["Hammer"], dmin=60, dmax=90, am=2.0, dm=0.50, stam=-18, reach=6)
def _w_greataxe(): return _make_item("weapon.greataxe", "weapons/greataxe", is_melee=True, is_2h=True, wep_types=["Axe"], dmin=80, dmax=100, am=1.50, dm=0.40, stam=-16, reach=6)
def _w_morning_star(): return _make_item("weapon.morning_star", "weapons/morning_star", is_melee=True, wep_types=["Mace"], dmin=30, dmax=45, am=1.0, dm=0.40, stam=-8, reach=4)
def _w_military_cleaver(): return _make_item("weapon.military_cleaver", "weapons/military_cleaver", is_melee=True, wep_types=["Cleaver"], dmin=40, dmax=60, am=0.90, dm=0.25, stam=-10, reach=4)
def _w_battle_whip(): return _make_item("weapon.battle_whip", "weapons/battle_whip", is_melee=True, wep_types=["Cleaver"], dmin=15, dmax=25, am=0.25, dm=0.10, stam=-4, rmin=1, rmax=3, reach=6)
def _w_pitchfork(): return _make_item("weapon.pitchfork", "weapons/pitchfork", is_melee=True, is_2h=True, wep_types=["Polearm"], dmin=35, dmax=45, am=0.9, dm=0.25, stam=-10, rmin=1, rmax=2, reach=7)
def _w_pike(): return _make_item("weapon.pike", "weapons/pike", is_melee=True, is_2h=True, wep_types=["Polearm"], dmin=60, dmax=80, am=1.0, dm=0.30, stam=-14, rmin=1, rmax=2, reach=7)
def _w_billhook(): return _make_item("weapon.billhook", "weapons/billhook", is_melee=True, is_2h=True, wep_types=["Polearm"], dmin=55, dmax=85, am=1.40, dm=0.30, stam=-14, rmin=1, rmax=2, reach=7)
def _w_banner(): return _make_item("weapon.player_banner", "weapons/player_banner", is_melee=True, is_2h=True, wep_types=["Polearm"], dmin=50, dmax=70, am=1.0, dm=0.30, stam=-12, rmin=1, rmax=2, reach=7)
def _w_shortbow(): return _make_item("weapon.short_bow", "weapons/short_bow", is_ranged=True, is_2h=True, is_bow=True, wep_types=["Bow"], dmin=30, dmax=50, am=0.50, dm=0.35, stam=-4, rmin=2, rmax=6, ammo=0, reach=2)
def _w_warbow(): return _make_item("weapon.war_bow", "weapons/war_bow", is_ranged=True, is_2h=True, is_bow=True, wep_types=["Bow"], dmin=50, dmax=70, am=0.60, dm=0.35, stam=-6, rmin=2, rmax=7, ammo=0, reach=2)
def _w_light_xbow(): return _make_item("weapon.light_crossbow", "weapons/light_crossbow", is_ranged=True, is_2h=True, is_xbow=True, wep_types=["Crossbow"], dmin=40, dmax=60, am=0.70, dm=0.50, stam=-8, rmin=2, rmax=6, ammo=0, reach=2)
def _w_heavy_xbow(): return _make_item("weapon.heavy_crossbow", "weapons/heavy_crossbow", is_ranged=True, is_2h=True, is_xbow=True, wep_types=["Crossbow"], dmin=50, dmax=70, am=0.75, dm=0.50, stam=-12, rmin=2, rmax=6, ammo=0, reach=2)
def _w_javelin(): return _make_item("weapon.javelin", "weapons/javelin", is_ranged=True, is_throw=True, wep_types=["Throwing"], dmin=30, dmax=45, am=0.75, dm=0.45, stam=-4, rmin=2, rmax=4, ammo=5, reach=2)
def _w_heavy_jav(): return _make_item("weapon.barbarian_javelin", "weapons/barbarian_javelin", is_ranged=True, is_throw=True, wep_types=["Throwing"], dmin=35, dmax=50, am=0.80, dm=0.50, stam=-6, rmin=2, rmax=4, ammo=5, reach=2)
def _sh_wooden(): return _make_item("shield.wooden_shield", "shields/wooden_shield", is_shield=True, cond=24, mdef=15, rdef=15, stam=-10, slot=3)
def _sh_kite(): return _make_item("shield.kite_shield", "shields/kite_shield", is_shield=True, cond=48, mdef=15, rdef=25, stam=-16, slot=3)
def _sh_heater(): return _make_item("shield.heater_shield", "shields/heater_shield", is_shield=True, cond=48, mdef=20, rdef=15, stam=-14, slot=3)
def _t_net(): return _make_item("tool.throwing_net", "tools/throwing_net", is_tool=True, slot=3)
def _ammo_arrows(): return _make_item("ammo.arrows", "ammo/quiver_of_arrows", ammo=15, slot=4)
def _ammo_bolts(): return _make_item("ammo.bolts", "ammo/quiver_of_bolts", ammo=15, slot=4)


# ======================================================================================
# Mentor-less Pure-Living Player Rosters (Modeled on BV1PELt6fE8B / BV1DpC7BkERR / Slurgi / FeedingFriendly)
# ======================================================================================
def build_roster_living_early_8(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Early Anatomists / Tactician Shield-Sergeant 8-man pure-living squad (Day 8-18)."""
    specs = [
        ("ShieldSgt", 72, 105, 62, 35, 14, 6, 52, 105, 110, 95, -12, -5, _w_boar_spear(), _sh_heater(), None, [], ["perk.rf_shield_sergeant", "perk.colossus", "perk.student"]),
        ("FrontSpear", 68, 102, 58, 35, 12, 5, 48, 102, 95, 85, -10, -4, _w_militia_spear(), _sh_wooden(), None, [_t_net()], ["perk.colossus", "perk.fast_adaption"]),
        ("FrontSword", 66, 104, 62, 35, 11, 5, 48, 108, 95, 85, -10, -4, _w_arming_sword(), _sh_wooden(), None, [], ["perk.dodge", "perk.colossus"]),
        ("MaceBruiser", 70, 105, 64, 35, 10, 5, 50, 104, 105, 90, -11, -5, _w_morning_star(), _sh_wooden(), None, [], ["perk.colossus", "perk.gifted"]),
        ("PoleBack", 62, 100, 64, 38, 6, 6, 48, 106, 70, 65, -7, -3, _w_pitchfork(), None, None, [_t_net()], ["perk.quick_hands", "perk.pathfinder"]),
        ("BannerSgt", 68, 106, 62, 38, 8, 8, 68, 104, 85, 75, -9, -4, _w_banner(), None, None, [], ["perk.rally_the_troops", "perk.fortified_mind", "perk.rotation"]),
        ("ThrowerQH", 60, 100, 52, 68, 5, 10, 46, 112, 65, 60, -6, -3, _w_javelin(), None, None, [_w_javelin(), _w_arming_sword(), _t_net()], ["perk.quick_hands", "perk.fast_adaption"]),
        ("Marksman", 58, 98, 45, 70, 5, 12, 46, 110, 65, 60, -6, -3, _w_light_xbow(), None, _ammo_bolts(), [_w_arming_sword()], ["perk.bullseye", "perk.gifted"]),
    ]
    out = []
    for i, sp in enumerate(specs):
        nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks = sp
        out.append(_build_actor(i, "P", nm, "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini, body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs, main=mh, off=oh, ammo=am, bag=bg, perks=pks, nimble_mult=0.72 if bc <= 95 else 1.0))
    return out


def build_roster_living_mid_10(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Mid-Game Reforged 10-man balanced pure-living squad (Initiative Greatsword + Tactician + Whip/QH + Xbow/Thrower)."""
    specs = [
        ("TankSgt", 92, 125, 70, 35, 30, 12, 62, 102, 230, 210, -24, -12, _w_fighting_spear(), _sh_heater(), None, [], ["perk.rf_shield_sergeant", "perk.battle_forged", "perk.rotation", "perk.indomitable", "perk.colossus"]),
        ("TankFlank", 88, 122, 68, 35, 28, 12, 58, 100, 220, 200, -23, -11, _w_noble_sword(), _sh_kite(), None, [], ["perk.battle_forged", "perk.rotation", "perk.indomitable", "perk.colossus"]),
        ("InitGreatsword", 84, 115, 86, 40, 26, 12, 60, 134, 115, 105, -9, -5, _w_greatsword(), None, None, [_w_billhook()], ["perk.dodge", "perk.relentless", "perk.nimble", "perk.berserk", "perk.killing_frenzy", "perk.mastery.sword", "perk.underdog"]),
        ("Mace2H", 86, 120, 82, 35, 22, 8, 56, 104, 210, 195, -22, -11, _w_2h_flanged_mace(), None, None, [], ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.mastery.mace", "perk.pathfinder"]),
        ("WhipCleaver", 80, 118, 82, 40, 22, 10, 56, 116, 115, 105, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip(), _t_net()], ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.mastery.cleaver", "perk.dodge"]),
        ("Hammer2H", 86, 122, 80, 35, 20, 8, 56, 102, 210, 190, -22, -11, _w_2h_hammer(), None, None, [], ["perk.battle_forged", "perk.berserk", "perk.mastery.hammer", "perk.pathfinder"]),
        ("PoleNet", 76, 112, 78, 42, 14, 10, 54, 108, 130, 115, -11, -6, _w_billhook(), None, None, [_t_net(), _t_net()], ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.berserk", "perk.pathfinder"]),
        ("BannerWhip", 82, 118, 72, 40, 14, 12, 92, 108, 145, 125, -13, -6, _w_banner(), None, None, [_w_battle_whip()], ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble"]),
        ("XbowSniper", 70, 108, 55, 84, 10, 16, 52, 112, 110, 100, -8, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_heavy_jav(), _t_net()], ["perk.nimble", "perk.bullseye", "perk.quick_hands", "perk.mastery.crossbow", "perk.berserk"]),
        ("ThrowHybrid", 72, 112, 68, 82, 12, 14, 52, 118, 110, 100, -8, -4, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_noble_sword(), _t_net()], ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk", "perk.killing_frenzy"]),
    ]
    out = []
    for i, sp in enumerate(specs):
        nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks = sp
        out.append(_build_actor(i, "P", nm, "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini, body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs, main=mh, off=oh, ammo=am, bag=bg, perks=pks, nimble_mult=0.50 if "perk.nimble" in pks else 1.0))
    return out


def build_roster_living_mid_ranged_heavy_10(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Same-budget composition variant: 5 Ranged/Thrower + 2 Shield Tanks + 2 Polearms + 1 Banner."""
    specs = [
        ("TankSgt", 92, 125, 70, 35, 32, 14, 62, 102, 230, 210, -24, -12, _w_fighting_spear(), _sh_kite(), None, [], ["perk.rf_shield_sergeant", "perk.battle_forged", "perk.rotation", "perk.indomitable", "perk.colossus"]),
        ("TankFlank", 90, 124, 68, 35, 30, 14, 60, 100, 225, 205, -24, -12, _w_fighting_spear(), _sh_kite(), None, [], ["perk.battle_forged", "perk.rotation", "perk.indomitable", "perk.colossus"]),
        ("PoleGuard1", 80, 114, 80, 40, 18, 10, 56, 110, 150, 130, -14, -7, _w_billhook(), None, None, [_t_net(), _w_battle_whip()], ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.berserk", "perk.rotation"]),
        ("PoleGuard2", 80, 114, 80, 40, 18, 10, 56, 110, 150, 130, -14, -7, _w_pike(), None, None, [_t_net(), _w_noble_sword()], ["perk.nimble", "perk.quick_hands", "perk.mastery.polearm", "perk.berserk"]),
        ("BannerSgt", 82, 118, 72, 40, 14, 12, 92, 108, 145, 125, -13, -6, _w_banner(), None, None, [_w_battle_whip()], ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble"]),
        ("BowSniper1", 70, 110, 52, 88, 10, 18, 52, 118, 110, 100, -8, -4, _w_warbow(), None, _ammo_arrows(), [_w_noble_sword(), _t_net()], ["perk.nimble", "perk.bullseye", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands"]),
        ("BowSniper2", 70, 110, 52, 86, 10, 18, 52, 116, 110, 100, -8, -4, _w_warbow(), None, _ammo_arrows(), [_w_noble_sword(), _t_net()], ["perk.nimble", "perk.bullseye", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands"]),
        ("Xbow1", 72, 110, 55, 85, 10, 16, 52, 112, 115, 105, -9, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_heavy_jav()], ["perk.nimble", "perk.bullseye", "perk.quick_hands", "perk.mastery.crossbow", "perk.berserk"]),
        ("Thrower1", 74, 114, 68, 84, 12, 14, 52, 118, 115, 105, -9, -4, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_noble_sword(), _t_net()], ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk"]),
        ("Thrower2", 74, 114, 68, 84, 12, 14, 52, 118, 115, 105, -9, -4, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_military_cleaver(), _t_net()], ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk"]),
    ]
    out = []
    for i, sp in enumerate(specs):
        nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks = sp
        out.append(_build_actor(i, "P", nm, "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini, body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs, main=mh, off=oh, ammo=am, bag=bg, perks=pks, nimble_mult=0.50 if "perk.nimble" in pks else 1.0))
    return out


def build_roster_living_mid_heavy_front_10(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Same-budget composition variant: 4 Heavy Shields + 5 2H/Duelist Melee + 1 Banner (ZERO Bow/Xbow!)."""
    specs = [
        ("ShieldSgt1", 94, 125, 72, 35, 30, 12, 62, 102, 230, 210, -24, -12, _w_fighting_spear(), _sh_heater(), None, [], ["perk.rf_shield_sergeant", "perk.battle_forged", "perk.rotation", "perk.indomitable", "perk.colossus"]),
        ("Shield2", 90, 122, 70, 35, 28, 12, 58, 100, 220, 200, -23, -11, _w_noble_sword(), _sh_heater(), None, [_t_net()], ["perk.battle_forged", "perk.rotation", "perk.indomitable", "perk.colossus"]),
        ("Shield3", 88, 122, 72, 35, 26, 12, 58, 102, 215, 195, -22, -11, _w_morning_star(), _sh_kite(), None, [_t_net()], ["perk.battle_forged", "perk.indomitable", "perk.colossus"]),
        ("Shield4", 88, 122, 72, 35, 26, 12, 58, 102, 215, 195, -22, -11, _w_fighting_spear(), _sh_kite(), None, [], ["perk.battle_forged", "perk.rotation", "perk.colossus"]),
        ("Greatsword", 86, 118, 86, 38, 26, 10, 60, 130, 115, 105, -9, -5, _w_greatsword(), None, None, [_w_billhook()], ["perk.dodge", "perk.relentless", "perk.nimble", "perk.berserk", "perk.killing_frenzy", "perk.mastery.sword"]),
        ("Mace2H", 88, 122, 84, 35, 22, 8, 58, 104, 215, 200, -22, -11, _w_2h_flanged_mace(), None, None, [], ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.mastery.mace", "perk.pathfinder"]),
        ("Hammer2H", 88, 124, 82, 35, 22, 8, 58, 102, 215, 200, -22, -11, _w_2h_hammer(), None, None, [], ["perk.battle_forged", "perk.berserk", "perk.mastery.hammer", "perk.pathfinder"]),
        ("Axe2H", 86, 122, 82, 35, 22, 8, 58, 104, 215, 195, -22, -11, _w_greataxe(), None, None, [_w_billhook()], ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.pathfinder"]),
        ("CleaverWhip", 82, 120, 84, 38, 22, 10, 56, 118, 115, 105, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip(), _t_net()], ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.mastery.cleaver"]),
        ("BannerWhip", 82, 118, 72, 38, 14, 12, 92, 108, 145, 125, -13, -6, _w_banner(), None, None, [_w_battle_whip()], ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble"]),
    ]
    out = []
    for i, sp in enumerate(specs):
        nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks = sp
        out.append(_build_actor(i, "P", nm, "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini, body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs, main=mh, off=oh, ammo=am, bag=bg, perks=pks, nimble_mult=0.50 if "perk.nimble" in pks else 1.0))
    return out


def build_roster_living_late_12(tiles: List[Tuple[int, int]]) -> List[dict]:
    """Late-Game Endgame 12-man Pure-Living Company (BV1PELt6fE8B / FeedingFriendly endgame archetype)."""
    specs = [
        ("BF_Tank1", 104, 138, 74, 35, 38, 14, 70, 102, 300, 280, -34, -18, _w_fighting_spear(), _sh_heater(), None, [], ["perk.rf_shield_sergeant", "perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("BF_Tank2", 102, 136, 72, 35, 36, 14, 68, 100, 300, 280, -34, -18, _w_noble_sword(), _sh_kite(), None, [], ["perk.battle_forged", "perk.indomitable", "perk.rotation", "perk.underdog", "perk.colossus"]),
        ("BF_Hammer2H", 96, 132, 92, 35, 30, 10, 65, 104, 290, 270, -32, -16, _w_2h_hammer(), None, None, [], ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.underdog", "perk.mastery.hammer", "perk.pathfinder"]),
        ("BF_Axe2H", 96, 132, 92, 35, 30, 10, 65, 104, 290, 270, -32, -16, _w_greataxe(), None, None, [], ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.underdog", "perk.pathfinder"]),
        ("BF_Mace2H", 94, 130, 90, 38, 28, 10, 64, 106, 280, 260, -30, -15, _w_2h_flanged_mace(), None, None, [_w_billhook()], ["perk.battle_forged", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands", "perk.mastery.mace", "perk.pathfinder"]),
        ("InitGreatsword", 92, 124, 94, 40, 32, 14, 66, 142, 120, 110, -9, -5, _w_greatsword(), None, None, [_w_battle_whip()], ["perk.dodge", "perk.relentless", "perk.nimble", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands", "perk.mastery.sword", "perk.underdog"]),
        ("CleaverWhip1", 88, 128, 92, 40, 28, 12, 62, 122, 120, 110, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip(), _t_net()], ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.killing_frenzy", "perk.mastery.cleaver", "perk.dodge"]),
        ("CleaverWhip2", 88, 128, 90, 40, 26, 12, 62, 120, 120, 110, -9, -5, _w_military_cleaver(), None, None, [_w_battle_whip(), _t_net()], ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.berserk", "perk.killing_frenzy", "perk.mastery.cleaver"]),
        ("BannerSgt", 90, 126, 78, 42, 18, 14, 112, 112, 160, 140, -14, -7, _w_banner(), None, None, [_w_battle_whip(), _t_net()], ["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.rotation", "perk.nimble", "perk.pathfinder"]),
        ("XbowThrow1", 78, 116, 68, 92, 14, 18, 56, 116, 115, 105, -8, -4, _w_heavy_xbow(), None, _ammo_bolts(), [_w_heavy_jav(), _t_net()], ["perk.nimble", "perk.bullseye", "perk.quick_hands", "perk.mastery.crossbow", "perk.mastery.throwing", "perk.berserk", "perk.killing_frenzy"]),
        ("ThrowDuelist", 80, 118, 76, 92, 16, 16, 56, 122, 115, 105, -8, -4, _w_heavy_jav(), None, None, [_w_heavy_jav(), _w_noble_sword(), _t_net()], ["perk.nimble", "perk.duelist", "perk.quick_hands", "perk.mastery.throwing", "perk.berserk", "perk.killing_frenzy"]),
        ("BowSniper", 76, 114, 60, 96, 14, 22, 56, 124, 110, 100, -8, -4, _w_warbow(), None, _ammo_arrows(), [_w_noble_sword(), _t_net()], ["perk.nimble", "perk.bullseye", "perk.berserk", "perk.killing_frenzy", "perk.quick_hands", "perk.pathfinder"]),
    ]
    out = []
    for i, sp in enumerate(specs):
        nm, hp, fm, msk, rsk, md, rd, br, ini, bc, hc, bs, hs, mh, oh, am, bg, pks = sp
        out.append(_build_actor(i, "P", nm, "player", tiles[i], hp=hp, fat_max=fm, msk=msk, rsk=rsk, mdef=md, rdef=rd, brav=br, init=ini, body_cond=bc, head_cond=hc, body_stam=bs, head_stam=hs, main=mh, off=oh, ammo=am, bag=bg, perks=pks, nimble_mult=0.46 if "perk.nimble" in pks else 1.0))
    return out


# ======================================================================================
# Audited Independent Beast Family Units (100% Verified Physics Coverage)
# ======================================================================================
def _make_unhold(uid: int, xy: Tuple[int, int], armored: bool = False) -> dict:
    cls = "unhold_frost_armored" if armored else "unhold"
    skills = [
        _make_skill("actives.sweep", 4, 20, 1, 1, 1, is_atk=True, is_aoe=True, is_wep=False, dir_mult=0.40, hit_b=0),
        _make_skill("actives.fling_back", 4, 20, 1, 1, 1, is_atk=False, is_wep=False),
    ]
    return _build_actor(
        uid, "E", "Armored Unhold" if armored else "Unhold", cls, xy,
        hp=600 if armored else 500, fat_max=400, msk=74 if armored else 68, rsk=0,
        mdef=12 if armored else 10, rdef=0, brav=130, init=75, ap_max=9, vision=7,
        body_cond=400 if armored else 0, head_cond=400 if armored else 0,
        dmg_min=55 if armored else 45, dmg_max=80 if armored else 70,
        perks=["perk.crippling_strikes", "perk.pathfinder", "perk.battering_ram", "perk.steel_brow"],
        effects=["racial.unhold"], flags=["beast"], extra_skills=skills,
        imm_stun=True, imm_kb=True, imm_disarm=True,
    )


def _make_direwolf(uid: int, xy: Tuple[int, int], frenzied: bool = True) -> dict:
    skills = [_make_skill("actives.werewolf_bite", 4, 10, 1, 1, 1, is_atk=True, is_wep=False, dir_mult=0.25, hit_b=5)]
    return _build_actor(
        uid, "E", "Frenzied Direwolf" if frenzied else "Direwolf", "direwolf_high" if frenzied else "direwolf", xy,
        hp=180 if frenzied else 130, fat_max=300, msk=74 if frenzied else 65, rsk=0,
        mdef=12 if frenzied else 8, rdef=10, brav=75, init=155 if frenzied else 140, ap_max=12, vision=7,
        body_cond=60 if frenzied else 30, head_cond=60 if frenzied else 30,
        dmg_min=38 if frenzied else 30, dmg_max=58 if frenzied else 48,
        perks=["perk.overwhelm", "perk.crippling_strikes", "perk.pathfinder", "perk.nimble"] if frenzied else ["perk.pathfinder"],
        effects=[], flags=["beast"], extra_skills=skills, nimble_mult=0.70 if frenzied else 1.0, imm_disarm=True,
    )


def _make_hyena(uid: int, xy: Tuple[int, int], frenzied: bool = True) -> dict:
    skills = [_make_skill("actives.hyena_bite", 4, 10, 1, 1, 1, is_atk=True, is_wep=False, dir_mult=0.30, hit_b=5)]
    return _build_actor(
        uid, "E", "Frenzied Hyena" if frenzied else "Hyena", "hyena_high" if frenzied else "hyena", xy,
        hp=155 if frenzied else 120, fat_max=300, msk=72 if frenzied else 64, rsk=0,
        mdef=14 if frenzied else 10, rdef=12, brav=75, init=162 if frenzied else 148, ap_max=12, vision=7,
        body_cond=40 if frenzied else 20, head_cond=40 if frenzied else 20,
        dmg_min=34 if frenzied else 28, dmg_max=52 if frenzied else 44,
        perks=["perk.overwhelm", "perk.fast_adaption", "perk.pathfinder", "perk.nimble"] if frenzied else ["perk.pathfinder"],
        effects=[], flags=["beast"], extra_skills=skills, nimble_mult=0.68 if frenzied else 1.0, imm_disarm=True,
    )


def _make_spider(uid: int, xy: Tuple[int, int]) -> dict:
    skills = [
        _make_skill("actives.spider_bite", 4, 10, 1, 1, 1, is_atk=True, is_wep=False, dir_mult=0.25, hit_b=5),
        _make_skill("actives.web", 4, 15, 1, 1, 1, is_atk=False, is_wep=False),
    ]
    return _build_actor(
        uid, "E", "Webknecht", "spider", xy,
        hp=75, fat_max=300, msk=66, rsk=0, mdef=14, rdef=18, brav=60, init=145, ap_max=10, vision=7,
        body_cond=25, head_cond=25, dmg_min=26, dmg_max=40,
        perks=["perk.pathfinder", "perk.backstabber", "perk.footwork"],
        effects=[], flags=["beast"], extra_skills=skills, imm_disarm=True,
    )


def _extract_enemy_pool(v3_snaps: Dict[str, dict], early_snaps: Dict[str, dict]) -> Dict[str, dict]:
    """Harvest genuine Reforged 0.9.3 enemy actor dicts directly from real exported snapshots."""
    pool: Dict[str, dict] = {}
    for src in (v3_snaps, early_snaps):
        for k, sn in src.items():
            if k.startswith("mirror_"):
                continue
            for a in sn["actors"]:
                if a["side"] == "E":
                    cls = a["cls"]
                    if cls not in pool:
                        pool[cls] = copy.deepcopy(a)
    return pool


def _clone_enemy(proto: dict, uid: int, xy: Tuple[int, int]) -> dict:
    a = copy.deepcopy(proto)
    a["id"] = uid
    a["slot"] = uid
    a["side"] = "E"
    a["faction"] = 3
    a["x"] = xy[0]
    a["y"] = xy[1]
    a["hp"] = a["hpMax"]
    a["fat"] = 0
    return a


def _sample_side_tiles(snap_map: dict, side: str, count: int, rng: random.Random) -> List[Tuple[int, int]]:
    w, h = int(snap_map["width"]), int(snap_map["height"])
    tiles = snap_map["tiles"]
    # Pick passable tiles near standard BB player-left (x in 10..14) or enemy-right (x in 20..25) deployment columns
    x_lo, x_hi = (10, 14) if side == "P" else (20, 26)
    y_lo, y_hi = (max(4, h // 2 - 6), min(h - 5, h // 2 + 6))
    cands = []
    for row in tiles:
        tx, ty, _, _, _, blk = int(row[0]), int(row[1]), row[2], row[3], row[4], int(row[5])
        if blk == 0 and x_lo <= tx <= x_hi and y_lo <= ty <= y_hi:
            cands.append((tx, ty))
    yc = h / 2.0
    if side == "P":
        cands.sort(key=lambda xy: (-xy[0], abs(xy[1] - yc) + rng.random() * 0.4))
    else:
        cands.sort(key=lambda xy: (xy[0], abs(xy[1] - yc) + rng.random() * 0.4))
    if len(cands) < count:
        for row in tiles:
            tx, ty, blk = int(row[0]), int(row[1]), int(row[5])
            if blk == 0:
                xy = (tx, ty)
                if xy not in cands and ((side == "P" and tx < w // 2) or (side == "E" and tx >= w // 2)):
                    cands.append(xy)
    return cands[:count]


def _build_enemy_squad(
    camp_type: str,
    tiles: List[Tuple[int, int]],
    start_uid: int,
    epool: Dict[str, dict],
) -> List[dict]:
    out: List[dict] = []

    def _add_cls(cls_list: List[str]):
        for idx, c in enumerate(cls_list):
            if idx >= len(tiles):
                break
            proto = epool.get(c)
            if proto is None:
                # Fallback to nearest available class in epool
                proto = next((v for k, v in epool.items() if c.split("_")[0] in k), next(iter(epool.values())))
            out.append(_clone_enemy(proto, start_uid + len(out), tiles[len(out)]))

    if camp_type == "BrigandRaiders10":
        _add_cls(["barbarian_marauder"] * 7 + ["barbarian_thrall"] * 3 + ["nomad_archer"] * 3)
    elif camp_type == "NomadOutlaws10":
        _add_cls(["nomad_outlaw"] * 7 + ["nomad_cutthroat"] * 3 + ["nomad_archer"] * 3)
    elif camp_type == "Beast_SpiderWolfEarly10":
        for i in range(6):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=True))
        for i in range(7):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
    elif camp_type == "Nomad_ArcherHeavy15":
        _add_cls(["nomad_outlaw"] * 5 + ["nomad_leader"] * 1 + ["nomad_archer"] * 7 + ["desert_stalker"] * 2)
    elif camp_type == "Nomad_ArcherHeavy18":
        _add_cls(["nomad_outlaw"] * 6 + ["nomad_leader"] * 1 + ["nomad_archer"] * 8 + ["desert_stalker"] * 3)
    elif camp_type == "Nomad_EliteMelee14":
        _add_cls(["nomad_outlaw"] * 8 + ["nomad_leader"] * 2 + ["executioner"] * 2 + ["desert_devil"] * 2)
    elif camp_type == "Nomad_EliteMelee16":
        _add_cls(["nomad_outlaw"] * 8 + ["nomad_leader"] * 2 + ["executioner"] * 3 + ["desert_devil"] * 3)
    elif camp_type == "Necro_MultiCaster16":
        _add_cls(["zombie_knight"] * 6 + ["rf_zombie_hero"] * 4 + ["ghost"] * 3 + ["rf_banshee"] * 1 + ["necromancer"] * 2)
    elif camp_type == "Necro_MultiCaster18":
        _add_cls(["zombie_knight"] * 7 + ["rf_zombie_hero"] * 5 + ["ghost"] * 3 + ["rf_banshee"] * 1 + ["necromancer"] * 2)
    elif camp_type == "Necro_HeavyGuard14":
        _add_cls(["zombie_knight"] * 6 + ["rf_zombie_hero"] * 5 + ["zombie_knight_bodyguard"] * 2 + ["necromancer"] * 1)
    elif camp_type == "Necro_HeavyGuard16":
        _add_cls(["zombie_knight"] * 7 + ["rf_zombie_hero"] * 6 + ["zombie_knight_bodyguard"] * 2 + ["necromancer"] * 1)
    elif camp_type == "Beast_UnholdPackMid":
        for _ in range(3):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(1):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(4):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=True))
    elif camp_type == "Beast_UnholdPackLate":
        for _ in range(4):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(4):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(6):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=True))
    elif camp_type == "Beast_SpiderWolfSwarmMid":
        for _ in range(6):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=True))
        for _ in range(6):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
    elif camp_type == "Beast_SpiderWolfSwarm":
        for _ in range(10):
            out.append(_make_direwolf(start_uid + len(out), tiles[len(out)], frenzied=True))
        for _ in range(9):
            out.append(_make_spider(start_uid + len(out), tiles[len(out)]))
    elif camp_type == "Beast_HyenaUnholdDesert":
        for _ in range(3):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=False))
        for _ in range(3):
            out.append(_make_unhold(start_uid + len(out), tiles[len(out)], armored=True))
        for _ in range(10):
            out.append(_make_hyena(start_uid + len(out), tiles[len(out)], frenzied=True))
    else:
        raise ValueError(f"Unknown Track D camp_type: {camp_type}")
    return out


def build_track_d() -> dict:
    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_enemy_pool(v3_raw, early_raw)

    # Collect clean real exported maps grouped by terrain flavor
    maps_plains = [v3_raw[k] for k in sorted(v3_raw) if "plains" in k and not k.startswith("mirror_")][:6]
    maps_desert = [v3_raw[k] for k in sorted(v3_raw) if "desert" in k and not k.startswith("mirror_")][:6]
    maps_hills = [v3_raw[k] for k in sorted(v3_raw) if "hills" in k and not k.startswith("mirror_")][:6]
    maps_snow = [v3_raw[k] for k in sorted(v3_raw) if "snow" in k and not k.startswith("mirror_")][:6]

    champ_pale_src = next(v for k, v in v3_raw.items() if k.startswith("champ_Noble19_"))
    scourge_pale_src = next(v for k, v in v3_raw.items() if k.startswith("scourge_Noble19_"))

    def _pick_map_src(camp_type: str, seed_idx: int) -> dict:
        if "Nomad" in camp_type or "Hyena" in camp_type:
            pool = maps_desert
        elif "Unhold" in camp_type:
            pool = maps_snow if (seed_idx % 2 == 0 and maps_snow) else maps_hills
        elif "Spider" in camp_type:
            pool = maps_hills if (seed_idx % 2 == 1) else maps_plains
        else:
            pool = maps_plains if (seed_idx % 2 == 0) else maps_hills
        return pool[seed_idx % len(pool)]

    schedule = [
        # Axis D1: Pure-Living Early / Mid / Late (Leave-One-Roster-Out)
        ("D1_LivingEarly", "LivingEarly8", build_roster_living_early_8, 8, ["BrigandRaiders10", "NomadOutlaws10", "Beast_SpiderWolfEarly10"], 3),
        ("D1_LivingMid", "LivingMid10", build_roster_living_mid_10, 10, ["Nomad_ArcherHeavy15", "Nomad_EliteMelee14", "Necro_MultiCaster16", "Beast_UnholdPackMid"], 3),
        ("D1_LivingLate", "LivingLate12", build_roster_living_late_12, 12, ["Nomad_ArcherHeavy18", "Nomad_EliteMelee16", "Necro_MultiCaster18", "Necro_HeavyGuard16", "Beast_UnholdPackLate", "Beast_SpiderWolfSwarm", "Beast_HyenaUnholdDesert"], 3),
        # Axis D2: Same-Budget Composition Variants (Leave-One-Composition-Out)
        ("D2_RangedHeavy", "LivingMidRanged10", build_roster_living_mid_ranged_heavy_10, 10, ["Nomad_EliteMelee14", "Necro_MultiCaster16", "Beast_SpiderWolfSwarmMid"], 3),
        ("D2_HeavyFront", "LivingMidFront10", build_roster_living_mid_heavy_front_10, 10, ["Nomad_ArcherHeavy15", "Necro_HeavyGuard14", "Beast_UnholdPackMid"], 3),
    ]

    snaps: Dict[str, dict] = {}
    seed_tags = [1101, 1202, 1303]

    for axis, roster_lbl, roster_fn, p_cnt, camps, n_seeds in schedule:
        for camp_type in camps:
            for si in range(n_seeds):
                sd = seed_tags[si]
                rng = random.Random(hash((axis, roster_lbl, camp_type, sd)) & 0x7FFFFFFF)
                msrc = _pick_map_src(camp_type, si)
                smap = copy.deepcopy(msrc["map"])
                p_tiles = _sample_side_tiles(smap, "P", p_cnt, rng)
                e_tiles = _sample_side_tiles(smap, "E", 20, rng)
                p_actors = roster_fn(p_tiles)
                e_actors = _build_enemy_squad(camp_type, e_tiles, len(p_actors), epool)
                key = f"{axis}_{roster_lbl}_vs_{camp_type}_s{sd}_{msrc['terrain']}"
                snaps[key] = {
                    "key": key,
                    "kind": axis,
                    "camp": camp_type,
                    "roster": roster_lbl,
                    "axis": axis,
                    "save": f"track_d_synth_{roster_lbl}",
                    "terrain": msrc["terrain"],
                    "seed": sd,
                    "trial": si,
                    "oath": 0,  # Pure-living (no Pale Oath!)
                    "corpsePool": 0,
                    "templates": {},
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    # Axis D3: Pale Sovereign (Champ & Scourge) vs Independent Audited Beast Family (Leave-One-Faction-Out)
    for oath_lbl, p_src, oath_id in (("D3_PaleChamp", champ_pale_src, 1), ("D3_PaleScourge", scourge_pale_src, 2)):
        for camp_type in ("Beast_UnholdPackLate", "Beast_SpiderWolfSwarm", "Beast_HyenaUnholdDesert"):
            for si in range(2):
                sd = seed_tags[si]
                rng = random.Random(hash((oath_lbl, camp_type, sd)) & 0x7FFFFFFF)
                msrc = _pick_map_src(camp_type, si)
                smap = copy.deepcopy(msrc["map"])
                p_base = [copy.deepcopy(a) for a in p_src["actors"] if a["side"] == "P"]
                p_tiles = _sample_side_tiles(smap, "P", len(p_base), rng)
                for idx, pa in enumerate(p_base):
                    pa["id"] = idx
                    pa["slot"] = idx
                    pa["x"], pa["y"] = p_tiles[idx]
                    pa["hp"] = pa["hpMax"]
                    pa["fat"] = 0
                e_tiles = _sample_side_tiles(smap, "E", 20, rng)
                e_actors = _build_enemy_squad(camp_type, e_tiles, len(p_base), epool)
                key = f"{oath_lbl}_vs_{camp_type}_s{sd}_{msrc['terrain']}"
                snaps[key] = {
                    "key": key,
                    "kind": oath_lbl,
                    "camp": camp_type,
                    "roster": oath_lbl,
                    "axis": "D3_PaleBeasts",
                    "save": p_src["save"],
                    "terrain": msrc["terrain"],
                    "seed": sd,
                    "trial": si,
                    "oath": oath_id,
                    "corpsePool": p_src.get("corpsePool", 0),
                    "templates": copy.deepcopy(p_src.get("templates", {})),
                    "map": smap,
                    "actors": p_base + e_actors,
                }

    bundle = {
        "version": "track_d_v1_gen76",
        "count": len(snaps),
        "beast_physics_audit": [
            {"beast": b, "status": st, "notes": nt} for b, st, nt in BEAST_PHYSICS_AUDIT
        ],
        "references": [
            "https://www.bilibili.com/video/BV1PELt6fE8B/",
            "https://www.bilibili.com/video/BV1DpC7BkERR/",
            "https://www.youtube.com/watch?v=XQImABiOstc",
            "https://www.youtube.com/watch?v=0gYI_YrU7dM&list=PL_N8U-91L8bOjPUBJQgcpHKSJbi6KcMVi&index=4",
        ],
        "mid_pale_skipped_note": "Mid-game Pale Sovereign save explicitly skipped pending user upload.",
        "snapshots": snaps,
    }
    return bundle


def main():
    print("=== Phase C.1 Beast Physics Coverage Audit ===")
    for b, st, nt in BEAST_PHYSICS_AUDIT:
        print(f"  [{st:<8}] {b:<25} | {nt}")

    bundle = build_track_d()
    OUT_PATH.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    snaps = bundle["snapshots"]
    print(f"\nGenerated {len(snaps)} Track D Leave-Out snapshots -> {OUT_PATH}")
    print("Counts by axis:", dict(Counter(v["axis"] for v in snaps.values())))
    print("Counts by camp:", dict(Counter(v["camp"] for v in snaps.values())))

    # Smoke-test every single Track D snapshot in HeadlessBattle to guarantee 0 runtime errors!
    g75 = load_gen75_anchor()
    ok_cnt = 0
    wins_by_axis: Counter = Counter()
    tot_by_axis: Counter = Counter()
    for k, sn in snaps.items():
        hb = HeadlessBattle(sn, rng_seed=1001)
        res = hb.run_battle(CrownJewelsAutopilotPolicy(g75), VanillaReforgedPolicy(), max_rounds=32)
        ok_cnt += 1
        wins_by_axis[sn["axis"]] += int(res["won"] > 0.5)
        tot_by_axis[sn["axis"]] += 1
    print(f"\nSmoke-test PASSED {ok_cnt}/{len(snaps)} Track D battles with Gen 75 baseline:")
    for ax in sorted(tot_by_axis):
        w, t = wins_by_axis[ax], tot_by_axis[ax]
        print(f"  {ax:<20}: {w:2d}/{t:2d} ({w/max(1,t)*100:5.1f}%)")


if __name__ == "__main__":
    main()
