"""Battle Brothers v1.5.2.2 + Reforged 0.9.3 + Pale Sovereign Headless Tactical Engine.

Implements the complete tactical combat loop in pure in-memory Python + Numba:
- Exact hex grid topology, Dijkstra reachability, multi-turn A*, 3D LoS, and ZoC;
- Exact TurnSequenceBar (Phase-1 Initiative sorting `Init - Fat * 1.0`, `Wait` with
  Relentless / Reforged Phase-2 initiative ordering, Adrenaline +2000 Init);
- Exact Reforged `rf_reach` (`BonusPerReach = 5` diminishing curve, shield
  `DefensiveReachIgnore`, `HitEnemies` Reach-Advantage suppression until turn end / Wait,
  rooted `0.5x` reach, and `rf_polearm_adjacency` `-10%` malus);
- Exact Vanilla + Modular Vanilla hit/astray/shield/armor/HP/injury/bleed/daze/stun/net
  damage pipeline (`Battle Forged`, `Nimble`, `Indomitable`, `Duelist`, `Berserk`,
  `Killing Frenzy`, `Coup de Grace`, `Fast Adaptation`, `Overwhelm`, `Fearsome`,
  `Nine Lives`, `Skeleton` pierce resist, `Through the Ranks`);
- Exact Reforged movement-dependent perks (`Vigorous Assault`, `Spear Mastery` 0-AP,
  `Opportunist` corpse 0-AP throw, `Vanquisher`, `Hybridization` / `Quick Hands`);
- Exact Reforged morale cascade (`xpRatioMult`, distance power, ally-count resolve bonus,
  fleeing ZoC free AoO);
- All melee/ranged single-target, AoE (`reap`, `swing`, `shatter`, `split`, `thresh`),
  utility (`shieldwall`, `spearwall`, `riposte`, `indomitable`, `knock_back`, `hook`,
  `repel`, `rotation`, `footwork`, `rf_passing_step`, `rally_the_troops`, `rf_command`,
  `rf_hold_steady`, `rf_shield_bash`, `rf_pummel`, `throw_net`, `break_free`, `recover`,
  `adrenaline`, `reload_bolt`, weapon/bag swaps);
- Full Pale Sovereign Mentor & Champion mechanics (`pale_summon_zombie`,
  `pale_summon_skeleton`, `unleash_companion` Lich King, `possess_undead`,
  `bgp_necro_infusion`, `pale_weaken` + `pale_prey`, `bgp_necro_raise`,
  `pale_soul_strike`, `rf_squire` live-Knight buff).
"""

from __future__ import annotations

import contextlib
import copy
import math
import random
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Set, Tuple

import numpy as np

from .hex_numba import (
    build_all_pairs_dist,
    compute_reachable_dijkstra,
    count_hostile_zoc_at,
    find_approach_path_dijkstra,
    get_ranged_blocked_actors,
    has_line_of_sight,
    has_ranged_cover_blocker,
)

# Morale states matching ::Const.MoraleState
_SOUL_SPECIES_EXACT = frozenset({
    "rf_skeleton_heavy_elite", "rf_skeleton_heavy_elite_bodyguard",
    "rf_skeleton_medium_elite", "rf_skeleton_medium_elite_polearm",
    "skeleton_heavy_bodyguard", "rf_skeleton_centurion", "rf_skeleton_decanus",
    "zombie_knight", "zombie_knight_bodyguard", "rf_zombie_hero", "rf_zombie_hero_bodyguard",
    "zombie_betrayer", "zombie_boss", "rf_draugr_hero", "rf_draugr_huskarl", "rf_draugr_huskarl_bodyguard",
    "vampire", "vampire_low", "rf_vampire_lord",
    "rf_skeleton_legatus", "skeleton_boss",
    "skeleton_priest", "skeleton_lich", "rf_draugr_shaman",
    "orc_warlord", "orc_berserker", "rf_zombie_orc_warlord", "rf_zombie_orc_berserker",
    "barbarian_chosen", "barbarian_champion",
    "lindwurm",
    "unhold", "unhold_frost", "unhold_bog", "unhold_armored", "unhold_frost_armored",
    "schrat",
    "alp", "hexe",
    "ghoul_high",
    "swordmaster", "rf_fencer", "gladiator", "executioner", "desert_devil", "assassin", "desert_stalker",
    "knight", "hedge_knight", "rf_knight_anointed", "rf_marshal",
    "direwolf_high", "rf_hollenhund", "hyena_high",
    "trickster_god", "kraken",
})

_SOULBOUND_ELITE_CLS = frozenset({
    "skeleton_heavy", "skeleton_heavy_bodyguard", "skeleton_heavy_polearm",
    "rf_skeleton_heavy_elite", "rf_skeleton_heavy_elite_bodyguard",
    "rf_skeleton_medium_elite", "rf_skeleton_medium_elite_polearm",
    "rf_skeleton_legatus", "rf_skeleton_centurion", "rf_skeleton_decanus",
    "zombie_knight", "zombie_knight_bodyguard", "rf_zombie_hero", "rf_zombie_hero_bodyguard",
    "rf_draugr_huskarl", "rf_draugr_huskarl_bodyguard", "rf_draugr_hero",
    "skeleton_priest", "rf_draugr_shaman",
    "vampire", "vampire_low", "rf_vampire_lord",
})


def is_soul_species_cls(cls: str) -> bool:
    """Exact `pale_sovereign/souls.nut:9-45,188-209` collectible species check."""
    if not cls:
        return False
    base = cls.rsplit("/", 1)[-1]
    if base in _SOUL_SPECIES_EXACT:
        return True
    return any(tok in base for tok in ("vampire", "zombie_hero", "zombie_knight", "skeleton_heavy_elite", "skeleton_medium_elite"))


def is_soulbound_cls(cls: str) -> bool:
    """Exact `pale_sovereign/soulbound.nut:5-93,183-199` Soulbound elite undead corpse class check."""
    if not cls:
        return False
    base = cls.rsplit("/", 1)[-1]
    if base.startswith("bgp_undead_"):
        base = base[len("bgp_undead_"):]
    return base in _SOULBOUND_ELITE_CLS


MORALE_FLEEING = 0
MORALE_BREAKING = 1
MORALE_WAVERING = 2
MORALE_STEADY = 3
MORALE_CONFIDENT = 4
MORALE_IGNORE = 5

UTILITY_ATTACK_IDS = {
    "actives.knock_back",
    "actives.hook",
    "actives.repel",
    "actives.line_breaker",
    "actives.rf_line_breaker",
    "actives.rf_line_breaker_onslaught",
    "actives.rf_pummel",
    "actives.rf_shield_bash",
    "actives.rf_hook_shield",
    "actives.split_shield",
    "actives.pale_weaken",
    "actives.pale_corpse_shot",
    "actives.bgp_corpse_explosion",
    "actives.bgp_necro_curse_of_ages",
    "actives.companions_tame",
    "actives.warcry",
    "actives.horrific_scream",
    "actives.rf_wail",
    "actives.horror",
    "actives.miasma",
    "actives.insects",
    "actives.insect_swarm",
    "actives.root",
    "actives.wither",
    "actives.throw_net",
    "actives.fling_back",
    "actives.barbarian_drum",
    "actives.drums_of_war",
    "actives.barbarian_fury",
    "actives.crack_the_whip",
    "actives.sweep_zoc",
    "actives.unstoppable_charge",
    "actives.throw_daze_bomb",
    "actives.throw_fire_bomb",
    "actives.throw_smoke_bomb",
    "actives.fire_mortar",
    "actives.load_mortar",
    "actives.reload_handgonne",
}

ZERO_WEAPON_DMG_ATTACK_IDS = {
    "actives.knock_back",
    "actives.hook",
    "actives.repel",
    "actives.line_breaker",
    "actives.rf_line_breaker",
    "actives.rf_line_breaker_onslaught",
    "actives.rf_shield_bash",
    "actives.rf_hook_shield",
    "actives.disarm",
}

NON_HITCHANCE_SKILL_IDS = {
    "actives.split_shield",
    "actives.miasma",
    "actives.horror",
    "actives.hex",
    "actives.sleep",
    "actives.charm",
    "actives.insects",
    "actives.insect_swarm",
    "actives.root",
    "actives.wither",
    "actives.throw_net",
    "actives.rf_line_breaker",
    "actives.rf_line_breaker_onslaught",
    "actives.pale_weaken",
    "actives.rf_hook_shield",
    "actives.rf_cover_ally",
    "actives.throw_daze_bomb",
    "actives.throw_fire_bomb",
    "actives.throw_smoke_bomb",
    "actives.throw_acid_flask",
    "actives.holy_water",
    "actives.line_breaker",
    "actives.fling_back",
}

PIERCING_MELEE_SKILL_IDS = {
    "actives.thrust",
    "actives.stab",
    "actives.puncture",
    "actives.impale",
    "actives.prong",
    "actives.rupture",
    "actives.rf_gouge",
    "actives.lunge",
    "actives.military_pick",
    "actives.estoc_stab",
    "actives.skewer",
    "actives.perforate",
    "actives.deathblow",
    "actives.rf_flail_pole",
    "actives.rf_halberd_impale",
}

NO_HEADSHOT_CLS_SUBSTRS = (
    "warhound",
    "dreadwolf",
    "wolf",
    "hyena",
    "spider",
    "direwolf",
    "nachzehrer",
    "schrat",
    "lindwurm",
    "unhold",
    "serpent",
    "hollenhund",
)

# Exact Vanilla/Reforged temporary injury combat multipliers: (msk, rsk, mdef, rdef, dmg, init)
INJURY_STAT_MULTS: Dict[str, Tuple[float, float, float, float, float, float]] = {
    "injury.split_hand": (0.50, 0.50, 1.0, 1.0, 1.0, 1.0),
    "injury.broken_arm": (0.50, 0.50, 1.0, 1.0, 1.0, 1.0),
    "injury.cut_arm": (0.85, 0.85, 1.0, 1.0, 0.85, 1.0),
    "injury.cut_arm_sinew": (0.60, 0.60, 1.0, 1.0, 0.60, 1.0),
    "injury.pierced_arm_muscles": (0.75, 0.75, 1.0, 1.0, 0.75, 1.0),
    "injury.split_shoulder": (0.70, 0.70, 1.0, 1.0, 0.70, 1.0),
    "injury.pierced_hand": (0.80, 0.80, 1.0, 1.0, 1.0, 1.0),
    "injury.fractured_hand": (0.80, 0.80, 1.0, 1.0, 1.0, 1.0),
    "injury.injured_shoulder": (0.75, 0.75, 1.0, 1.0, 0.75, 1.0),
    "injury.dislocated_shoulder": (0.50, 0.50, 1.0, 1.0, 0.50, 1.0),
    "injury.crushed_finger": (0.90, 0.90, 1.0, 1.0, 1.0, 1.0),
    "injury.sliced_tendons": (0.75, 0.75, 1.0, 1.0, 1.0, 0.75),
    "injury.grazed_eye_socket": (0.90, 0.70, 1.0, 1.0, 1.0, 1.0),
    "injury.severe_concussion": (0.50, 0.50, 0.50, 0.50, 1.0, 0.50),
    "injury.fractured_skull": (0.85, 0.85, 0.85, 0.85, 1.0, 0.75),
    "injury.broken_elbow_joint": (0.70, 0.70, 1.0, 1.0, 0.70, 1.0),
    "injury.fractured_elbow": (1.0, 1.0, 0.75, 1.0, 1.0, 1.0),
    "injury.sprained_wrist": (0.85, 0.85, 1.0, 1.0, 1.0, 1.0),
    "injury.burnt_hands": (0.75, 0.75, 1.0, 1.0, 1.0, 1.0),
    "injury.cut_leg_muscles": (1.0, 1.0, 0.60, 0.60, 1.0, 0.60),
    "injury.cut_achilles_tendon": (1.0, 1.0, 0.60, 0.60, 1.0, 0.60),
    "injury.sprained_ankle": (1.0, 1.0, 0.85, 0.85, 1.0, 0.85),
    "injury.broken_leg": (1.0, 1.0, 1.0, 1.0, 1.0, 0.70),
    "injury.injured_knee_cap": (1.0, 1.0, 1.0, 1.0, 1.0, 0.75),
    "injury.grazed_neck": (1.0, 1.0, 1.0, 1.0, 1.0, 0.85),
    "injury.pierced_leg_muscles": (1.0, 1.0, 0.75, 0.75, 1.0, 0.75),
    "injury.burnt_legs": (1.0, 1.0, 0.85, 0.85, 1.0, 0.85),
    "injury.ripped_ear": (1.0, 1.0, 1.0, 1.0, 1.0, 0.90),
}


def _iv(v, default: int = 0) -> int:
    return default if v is None else int(v)


def _fv(v, default: float = 0.0) -> float:
    return default if v is None else float(v)


@dataclass
class ItemState:
    id: str
    script: str
    name: str
    slot: int
    blocked_slot: int
    is_melee: bool
    is_ranged: bool
    is_2h: bool
    is_shield: bool
    is_tool: bool
    is_throw: bool
    is_bow: bool
    is_xbow: bool
    is_firearm: bool
    wep_types: Set[str]
    cond: int
    cond_max: int
    stam_mod: int
    dmg_min: int
    dmg_max: int
    arm_mult: float
    dir_mult: float
    head_chance: int
    acc_add: int
    shield_dmg: int
    mdef: int
    rdef: int
    r_min: int
    r_max: int
    ammo: int
    ammo_max: int
    ammo_type: int
    is_loaded: bool
    reach: int
    val: int

    @staticmethod
    def from_dict(d: Optional[dict]) -> Optional["ItemState"]:
        if d is None:
            return None
        wep_types = set(d.get("wepTypes") or [])
        is_musical = "Musical" in wep_types or str(d.get("id") or "") == "weapon.barbarian_drum"
        is_melee = bool(d.get("isMelee", False)) and not is_musical
        is_ranged = bool(d.get("isRanged", False)) and not is_musical
        is_2h = bool(d.get("is2H", False))
        script_s = str(d.get("script") or "").lower()
        sh_dmg = _iv(d.get("shieldDmg"), 0)
        if sh_dmg <= 0 and is_melee:
            if "Hammer" in wep_types and is_2h:
                sh_dmg = 32 if "polehammer" in script_s else 36
            elif "Axe" in wep_types:
                sh_dmg = 36 if is_2h else (16 if "hand_axe" in script_s else 24)
            elif "Mace" in wep_types and is_2h:
                sh_dmg = 24
            elif ("Cleaver" in wep_types or "Sword" in wep_types) and is_2h:
                sh_dmg = 16
            elif "Cleaver" in wep_types:
                sh_dmg = 12
        return ItemState(
            id=str(d.get("id") or ""),
            script=str(d.get("script") or ""),
            name=str(d.get("name") or ""),
            slot=_iv(d.get("slot"), -1),
            blocked_slot=_iv(d.get("blockedSlot"), -1),
            is_melee=is_melee,
            is_ranged=is_ranged,
            is_2h=is_2h,
            is_shield=bool(d.get("isShield", False)),
            is_tool=bool(d.get("isTool", False)),
            is_throw=bool(d.get("isThrow", False)),
            is_bow=bool(d.get("isBow", False)),
            is_xbow=bool(d.get("isXbow", False)),
            is_firearm=bool(d.get("isFirearm", False)),
            wep_types=wep_types,
            cond=_iv(d.get("cond"), 0),
            cond_max=_iv(d.get("condMax"), 0),
            stam_mod=_iv(d.get("stamMod"), 0),
            dmg_min=_iv(d.get("dmgMin"), 0),
            dmg_max=_iv(d.get("dmgMax"), 0),
            arm_mult=_fv(d.get("armMult"), 1.0),
            dir_mult=_fv(d.get("dirMult"), 0.25),
            head_chance=_iv(d.get("headChance"), 0),
            acc_add=_iv(d.get("accAdd"), 0),
            shield_dmg=sh_dmg,
            mdef=_iv(d.get("mdef"), 0),
            rdef=_iv(d.get("rdef"), 0),
            r_min=max(0, _iv(d.get("rMin"), 1)),
            r_max=max(1, _iv(d.get("rMax"), 1)),
            ammo=_iv(d.get("ammo"), 0),
            ammo_max=_iv(d.get("ammoMax"), 0),
            ammo_type=_iv(d.get("ammoType"), -1),
            is_loaded=True if d.get("isLoaded") is None else bool(d.get("isLoaded")),
            reach=_iv(d.get("reach"), 0),
            val=_iv(d.get("val"), 0),
        )


@dataclass
class SkillState:
    id: str
    cls: str
    ap: int
    fat: int
    min_r: int
    max_r: int
    max_lvl: int
    is_atk: bool
    is_ranged: bool
    is_aoe: bool
    is_wep: bool
    is_targeted: bool
    dir_mult: float
    hit_bonus: int
    hit_per_tile: int
    shield_rel: bool
    sw_rel: bool
    spw_rel: bool
    ign_rip: bool
    free_uses_left: int
    scourge: bool
    rem_uses: int = -1
    used: bool = False
    base_fat: int = -1
    base_fat_mult: float = 1.0
    fat_adj: int = 0
    uses_hitchance: bool = True

    @staticmethod
    def from_dict(d: dict) -> "SkillState":
        sid = str(d["id"])
        hb = _iv(d.get("hitBonus"), 0)
        hpt = _iv(d.get("hitPerTile"), 0)
        # Populate exact Reforged ranged `AdditionalAccuracy` & `AdditionalHitChance` when snapshot exported 0
        if hb == 0:
            if sid == "actives.shoot_bolt":
                hb = 15
            elif sid in ("actives.aimed_shot", "actives.shoot_stake"):
                hb = 10
            elif sid == "actives.rf_arrow_to_the_knee":
                hb = -10
            elif sid in ("actives.throw_javelin", "actives.throw_axe", "actives.throw_spear", "actives.throw_balls"):
                hb = 20
        if hpt == 0:
            if sid in ("actives.shoot_bolt", "actives.shoot_stake"):
                hpt = -3
            elif sid == "actives.aimed_shot":
                hpt = -2
            elif sid in ("actives.quick_shot", "actives.rf_arrow_to_the_knee", "actives.rf_flaming_arrows"):
                hpt = -4
            elif sid in ("actives.throw_javelin", "actives.throw_axe", "actives.throw_spear", "actives.throw_balls"):
                hpt = -15
        uhc_raw = d.get("usesHitchance", d.get("uhc", True))
        weaken = sid == "actives.pale_weaken"
        scourge = bool(d.get("scourge", False)) or (weaken and _iv(d.get("maxR"), 5) == 6)
        return SkillState(
            id=sid,
            cls=str(d.get("cls") or ""),
            ap=(4 if scourge else 5) if weaken else _iv(d.get("ap"), 4),
            fat=_iv(d.get("fat"), 10),
            min_r=2 if weaken else _iv(d.get("minR"), 0),
            max_r=(6 if scourge else 5) if weaken else _iv(d.get("maxR"), 1),
            max_lvl=_iv(d.get("maxLvl"), 1),
            is_atk=bool(d.get("isAtk", False)),
            is_ranged=bool(d.get("isRanged", False)),
            is_aoe=bool(d.get("isAOE", False)),
            is_wep=bool(d.get("isWep", False)),
            is_targeted=True if d.get("isTargeted") is None else bool(d.get("isTargeted")),
            dir_mult=_fv(d.get("dirMult"), 0.25),
            hit_bonus=hb,
            hit_per_tile=hpt,
            shield_rel=True if d.get("shieldRel") is None else bool(d.get("shieldRel")),
            sw_rel=True if d.get("swRel") is None else bool(d.get("swRel")),
            spw_rel=True if d.get("spwRel") is None else bool(d.get("spwRel")),
            ign_rip=bool(d.get("ignRip", False)),
            free_uses_left=_iv(d.get("freeUses"), 0),
            scourge=scourge,
            used=bool(d.get("used", False)),
            rem_uses=_iv(d.get("remUses"), -1),
            base_fat=_iv(d.get("bFat"), -1),
            base_fat_mult=_fv(d.get("fMult"), 1.0),
            fat_adj=_iv(d.get("fatAdj"), 0),
            uses_hitchance=bool(uhc_raw),
        )


@dataclass(slots=True)
class PaleCombatState:
    ghost: bool = False
    ward: int = 0
    nether_round: int = -1
    banshee_used: bool = False
    banshee_veil_round: int = -1
    phase_turns: int = 0
    phase_round: int = -1
    ether_stacks: int = 0
    ether_hit: bool = False
    reform_spent: bool = False
    mist_round: int = 1
    shaken_stacks: int = 0
    chill_turns: int = 0
    malaise: bool = False
    numb_turns: int = 0
    followers: int = 0

    @classmethod
    def from_snapshot(cls, raw: dict, effects: set[str]) -> "PaleCombatState":
        ghost = bool(raw.get("pGhost")) or "racial.pale_ghost" in effects
        return cls(
            ghost=ghost, ward=int(raw.get("gWard", int(ghost))),
            nether_round=int(raw.get("gStepUsed", -1)), banshee_used=bool(raw.get("gBansheeUsed")),
            banshee_veil_round=int(raw.get("gVeilUsed", -1)), phase_turns=int(raw.get("gPhase", 0)),
            phase_round=int(raw.get("gPhaseUsed", -1)), ether_stacks=int(raw.get("gEther", 0)),
            ether_hit=bool(raw.get("gEtherHit")), reform_spent=raw.get("gReform") == 2,
            mist_round=int(raw.get("gMist", 1)), shaken_stacks=int(raw.get("gShaken", 0)),
            chill_turns=int(raw.get("gChill", 0)), malaise=bool(raw.get("gMalaise")),
            numb_turns=int(raw.get("gNumb", 0)), followers=int(raw.get("flwFlags", 0)),
        )


PALE_FOLLOWER_BANSHEE = 1
PALE_FOLLOWER_EMBALMER = 2
PALE_FOLLOWER_EMBALMER_MASTER = 4
PALE_FOLLOWER_WIGHT = 8
PALE_FOLLOWER_BLOOD = 16
PALE_FOLLOWER_BLOOD_FEAST = 32


@dataclass
class ActorState:
    uid: int  # compact array index 0..M-1
    orig_id: int
    slot: int
    faction: int
    side: int  # 0 = Player/Allies, 1 = Enemy
    name: str
    cls: str
    tile: int
    xp: int
    morale: int
    max_morale: int
    hp: int
    hp_max: int
    ap: int
    ap_max: int
    fat: int
    fat_max: int
    fat_rec: int
    vision: int
    ideal_range: int
    ap_costs: np.ndarray
    fat_costs: np.ndarray
    lvl_ap: int
    lvl_fat: int
    max_trav_lvl: int
    flags: Set[str]
    will: int
    nimble_mult: float

    # Combat properties (snapshotted from live engine & dynamically updated on weapon swap / buffs)
    base_msk: int
    base_rsk: int
    base_mdef: int
    base_rdef: int
    base_brav: int
    base_init: int

    msk: int
    rsk: int
    mdef: int
    rdef: int
    brav: int
    dmg_min: int
    dmg_max: int
    dmg_reg_mult: float
    dmg_arm_mult: float
    dmg_tot_mult: float
    melee_mult: float
    ranged_mult: float
    dir_mult: float
    dir_add: float
    dir_melee_add: float
    dir_ranged_add: float
    head_chance: int
    head_mult: float
    fat_dealt_mult: float
    reach: int
    off_ri: int
    def_ri: int
    bonus_ra: int
    aff_reach: bool
    surr_bonus: float
    surr_def: float
    recv_tot: float
    recv_reg: float
    recv_arm: float
    recv_melee: float
    recv_ranged: float
    reroll_def: int
    imm_stun: bool
    imm_root: bool
    imm_kb: bool
    imm_disarm: bool
    imm_bleed: bool
    imm_daze: bool
    aff_dying: bool
    aff_fleeing: bool
    tgt_attr: float
    spec_shield: bool

    main: Optional[ItemState]
    off: Optional[ItemState]
    body: Optional[ItemState]
    head: Optional[ItemState]
    ammo: Optional[ItemState]
    acc: Optional[ItemState]
    bag: List[ItemState]

    perks: Set[str]
    effects: Set[str]
    skills: Dict[str, SkillState]
    agent_cls: str
    flank_mult: float = 1.0
    multi_opp_mult: float = 1.25
    form_mult: float = 1.2
    def_mult: float = 1.0
    prefer_wait: bool = False
    prefer_careful: bool = False
    ranged_tgt_mult: float = 1.0

    # Dynamic per-battle / per-turn runtime status counters
    alive: bool = True
    is_turn_done: bool = False
    wait_spent: bool = False
    waited_last_round: bool = False
    decisive_stacks: int = 0
    tempo_init: int = 0
    tiles_moved_this_turn: int = 0
    spear_mastery_spent: bool = False
    berserk_spent_this_turn: bool = False
    quick_hands_spent: bool = False
    opportunist_primed: bool = False
    opportunist_turns: int = 2
    opportunist_left: int = 2
    vanquisher_tiles: Set[int] = field(default_factory=set)
    vanquisher_active: bool = False
    vanquisher_spent: bool = False
    fast_adapt_stacks: int = 0
    overwhelm_stacks: int = 0
    reach_adv_stacks: int = 0
    hit_enemies_reach: Set[int] = field(default_factory=set)
    stun_turns: int = 0
    daze_turns: int = 0
    stagger_turns: int = 0
    knee_arrow_turns: int = 0
    covered_by_ally_uid: int = -1
    disarm_turns: int = 0
    bleed_stacks: List[int] = field(default_factory=list)  # remaining turns per 5/10 bleed stack
    kf_turns: int = 0
    possessed_turns: int = 0
    possess_will: int = 0
    infusion_turns: int = 0
    weaken_turns: int = 0
    weaken_amt: int = 0
    wight_order: bool = False
    pale: PaleCombatState = field(default_factory=PaleCombatState)
    prey_turns: int = 0
    curse_turns: int = 0
    curse_will: int = 0
    shot_mark_turns: int = 0
    command_buff: bool = False
    hold_steady_turns: int = 0
    nine_lives_spent: bool = False
    nine_lives_active: bool = False
    unlife_spent: bool = False
    injury_count: int = 0
    is_summon: bool = False
    is_lich: bool = False
    is_promoted_lich: bool = False
    is_pet: bool = False
    is_formation_summon: bool = False
    form_joined: bool = False
    form_visited_round: int = -1
    form_visited_tiles: Set[int] = field(default_factory=set)
    lich_rot_used_round: int = -1
    ranged_bait_stepped_round: int = -1
    cohesive_moved_round: int = -1
    pale_leader: int = 0
    fly_swarm_adj: int = 0
    has_echo_aura: bool = False
    has_doom_aura: bool = False
    surge_round: int = -1
    cur_round_surge: bool = False
    weaken_cast_round: int = -1
    graft_bone_pool: int = 0
    graft_bone_thorns: int = 0
    graft_tendon: bool = False
    killed_tile_this_turn: int = -1
    goblin_poison_turns: int = 0
    insect_swarm_turns: int = 0
    wither_turns: int = 0
    distracted_turns: int = 0
    wolf_bite_used_this_turn: bool = False
    passing_step_ready: bool = False
    base_head_arm: int = 0
    base_head_arm_max: int = 0
    base_body_arm: int = 0
    base_body_arm_max: int = 0
    r1_dodge_bonus: int = 0
    res_any: bool = False
    res_phys: bool = False
    init_vis: bool = True
    orig_side: int = 0
    revealed_in_bush_round: int = -1
    is_non_combatant: bool = False
    exploit_opponents: Set[int] = field(default_factory=set)

    # Phase 0.2 physics alignment fields (Reforged 0.9.3 + Pale Sovereign + BGP + BP)
    r1_morale: int = MORALE_STEADY
    r1_sin_allies: int = 0
    r1_entrenched_bonus: int = 0
    r1_living_bond_comrade: bool = False
    r1_legatus_baked: bool = False
    base_stamina: int = 100
    armor_stam_mod: int = 0
    nimble_hp_mult: float = 1.0
    nimble_arm_mult: float = 1.0
    poise_hp_mult: float = 1.0
    poise_arm_mult: float = 1.0
    soften_blows_used: bool = False
    battle_flow_used: bool = False
    undead_poison_turns: int = 0
    rattled_turns: int = 0
    worn_down_turns: int = 0
    si_miss_stacks: int = 0
    si_hit_stacks: int = 0
    rush_battle_stacks: int = 0
    rush_battle_new: int = 0
    entrenched_stacks: int = 0
    battle_fervor_stacks: int = 0
    double_strike_ready: bool = False
    combo_ready: bool = False
    tempo_fat_mult: float = 1.0
    dismantled_body: int = 0
    dismantled_head: int = 0
    pattern_recog: Dict[int, int] = field(default_factory=dict)
    head_hunter_ready: bool = False
    inspiring_ap_bonus: int = 0
    used_skill_this_turn: bool = False
    turn_started: bool = False
    attacked_this_turn: bool = False
    has_legatus_aura: bool = False
    has_centurion_aura: bool = False
    has_decanus_aura: bool = False
    has_shield_sergeant_aura: bool = False
    adj_ally_count: int = 0
    adj_phalanx_allies: int = 0
    adj_undead_ally: bool = False
    adj_undead_count: int = 0
    r1_adj_undead_count: int = 0
    adj_living_ally: bool = False
    r1_adj_living_ally: bool = False
    adj_confident_living: bool = False
    adj_former_comrade: bool = False
    ghostlike_ready: bool = False
    r1_shield_mdef: int = 0
    r1_shield_rdef: int = 0
    r1_init_base: int = 100
    r1_cp_init: int = 100
    r1_equip_stam: int = 0
    distracted_dodge_synced: bool = True
    r1_msk_unbaked: float = -9999.0
    r1_rsk_unbaked: float = -9999.0
    r1_mdef_unbaked: float = -9999.0
    r1_rdef_unbaked: float = -9999.0
    formidable_unregistered: Set[int] = field(default_factory=set)
    base_body_reach: int = 2
    r1_dead_cmd: bool = False
    r1_pale_banner: bool = False
    has_pale_banner_aura: bool = False
    r1_immortal_guard: bool = False
    has_immortal_guard_aura: bool = False
    r1_legatus_dmg: bool = False
    r1_legatus_recv: bool = False
    r1_centurion_aura: bool = False
    r1_curse: bool = False
    whirling_death_stacks: int = 0
    sweeping_strikes_active: bool = False
    sweeping_strikes_targets: Set[int] = field(default_factory=set)
    steady_brace_active: bool = True
    bloodlust_stacks: int = 0
    follow_up_procs: int = 0
    for_free_proc_mult: float = 1.0
    from_all_sides_stacks: int = 0
    injuries: Set[str] = field(default_factory=set)
    vigilant_ap_bonus: int = 0
    sanguinary_uses_left: int = 2
    sanguinary_spent_attack: bool = False
    bleed_added_this_turn: int = 0
    has_self_resurrected: bool = False

    def __post_init__(self):
        if self.r1_msk_unbaked < -9000.0:
            self.r1_msk_unbaked = float(self.msk)
        if self.r1_rsk_unbaked < -9000.0:
            self.r1_rsk_unbaked = float(self.rsk)
        if self.r1_mdef_unbaked < -9000.0:
            self.r1_mdef_unbaked = float(self.mdef)
        if self.r1_rdef_unbaked < -9000.0:
            self.r1_rdef_unbaked = float(self.rdef)

    def _shield_live_def(self) -> Tuple[int, int]:
        """Exact Reforged `shield.nut` fatigue-scaled shield MDef/RDef (`1.0` during Shieldwall, -75% if hooked)."""
        if not self.has_shield or self.off is None:
            return 0, 0
        spec_m = 1.25 if self.spec_shield else 1.0
        if "effects.shieldwall" in self.effects:
            rf_m = 1.0
        else:
            fat_pct = self.fat / float(max(1, self.fat_max))
            rf_m = max(0.0, 1.0 - (0.25 if self.spec_shield else 0.50) * fat_pct)
        m_d = int(math.floor(int(math.floor(self.off.mdef * rf_m)) * spec_m))
        r_d = int(math.floor(int(math.floor(self.off.rdef * rf_m)) * spec_m))
        if "effects.rf_hooked_shield" in self.effects:
            m_d -= int(math.floor(m_d * 0.75))
            r_d -= int(math.floor(r_d * 0.75))
        return m_d, r_d

    def _injury_stat_mult(self, idx: int) -> float:
        """Exact temporary injury multiplier (0=msk, 1=rsk, 2=mdef, 3=rdef, 4=dmg, 5=init)."""
        if "effects.adrenaline" in self.effects:
            return 1.0
        if self.injuries:
            m = 1.0
            for iid in self.injuries:
                tup = INJURY_STAT_MULTS.get(iid)
                if tup is not None:
                    m *= tup[idx]
            return max(0.25, m)
        if self.injury_count > 0:
            if idx in (2, 3):
                return 1.0
            if idx == 5:
                return max(0.65, 1.0 - 0.08 * self.injury_count)
            return max(0.70, 1.0 - 0.08 * self.injury_count)
        return 1.0

    def uses_fatigue(self) -> bool:
        """Return True for living actors AND permanent Pale undead player brothers (FatigueEffectMult > 0)."""
        if "undead" not in self.flags:
            return True
        if self.cls == "player" and not self.is_lich and not self.is_summon and "bgp_necro_minion" not in self.flags:
            return True
        return False

    def encumbrance_level(self) -> int:
        """Exact Reforged `rf_encumbrance_effect.nut` level (0..4) for player-controlled armored units."""
        if "effects.rf_encumbrance" not in self.effects or self.armor_stam_mod < 20:
            return 0
        if self.fat_max < 20:
            return 4
        if self.fat_max < 30:
            return 3
        if self.fat_max < 40:
            return 2
        if self.fat_max < 50:
            return 1
        return 0

    def encumbrance_turn_fat(self) -> int:
        lv = self.encumbrance_level()
        if lv == 0:
            return 0
        if lv == 1:
            return 1
        if lv <= 3:
            return 2
        return 3

    def _morale_stat_mult(self, m_state: int) -> float:
        if "undead" in self.flags or m_state == MORALE_IGNORE:
            return 1.0
        if m_state == MORALE_CONFIDENT:
            return 1.10
        if m_state == MORALE_WAVERING:
            return 0.90
        if m_state == MORALE_BREAKING:
            return 0.80
        if m_state == MORALE_FLEEING:
            return 0.70
        return 1.0

    def _morale_ratio(self) -> float:
        r1_m = self._morale_stat_mult(self.r1_morale)
        cur_m = self._morale_stat_mult(self.morale)
        return cur_m / r1_m if r1_m > 0.0 else 1.0

    def dynamic_ap_max(self) -> int:
        base_m = 12 if self.possessed_turns > 0 else self.ap_max
        if self.possessed_turns > 0 and self.graft_tendon:
            base_m += 2
        if self.infusion_turns > 0:
            base_m += 4
        if self.inspiring_ap_bonus > 0:
            base_m += self.inspiring_ap_bonus
        if self.vigilant_ap_bonus > 0:
            base_m += self.vigilant_ap_bonus
        if self.curse_turns > 0:
            base_m = max(0, base_m - 1)
        if self.undead_poison_turns > 0 and "undead" not in self.flags:
            base_m = max(2, base_m - 2)
        if self.goblin_poison_turns > 0 and "undead" not in self.flags:
            base_m = max(2, base_m - 2)
        return base_m

    def effective_tgt_attr(self) -> float:
        """Dynamic target attraction multiplier including `perk.rf_decisive` 3-stack `×1.10`."""
        ta = float(self.tgt_attr)
        if "perk.rf_decisive" in self.perks and self.decisive_stacks >= 3:
            ta *= 1.10
        return ta

    def bleed_malus_mult(self) -> float:
        """Exact Reforged `bleeding_effect.nut`: `1 - min(0.5, 2 * bleed_dmg / hp) * (0.5 if hold_out else 1.0)`."""
        if not self.bleed_stacks:
            return 1.0
        bleed_mult = 0.5 if "perk.hold_out" in self.perks else 1.0
        debuff = min(0.5, 2.0 * float(len(self.bleed_stacks) * 5) / float(max(1, self.hp))) * bleed_mult
        return max(0.0, 1.0 - debuff)

    def effective_bravery(self) -> float:
        """Live effective Bravery including `rf_decisive`, `rf_bloodlust`, `rf_hold_steady`, `daze`, `bleeding`, and `fly_swarm`."""
        brav = float(self.brav) - float(self.fly_swarm_adj * 3)
        if self.hold_steady_turns > 0:
            brav += 10.0
        if "perk.rf_decisive" in self.perks and self.decisive_stacks >= 1:
            brav *= 1.15
        if "perk.rf_bloodlust" in self.perks and self.bloodlust_stacks > 0:
            brav *= 1.0 + 0.15 * float(self.bloodlust_stacks)
        if self.daze_turns > 0:
            brav *= 0.85
        if self.bleed_stacks:
            brav *= self.bleed_malus_mult()
        return brav

    def can_second_wind_wait(self) -> bool:
        """Reforged `perk.rf_second_wind`: waiting recovers AP up to `min(4, dynamic_ap_max())` even when last in queue."""
        return (
            "perk.rf_second_wind" in self.perks
            and not self.wait_spent
            and self.ap < min(4, self.dynamic_ap_max())
        )

    def can_continue_turn(self) -> bool:
        """Single-actor turn-loop continuation condition (decouples `ap >= 2` for unwaited Second Wind units)."""
        return self.ap >= 2 or self.can_second_wind_wait()

    @property
    def ignores_movement_zoc(self) -> bool:
        return bool(self.pale.followers & PALE_FOLLOWER_BANSHEE)

    def move_ap_costs(self) -> np.ndarray:
        drop = (1 if self.infusion_turns > 0 else 0) + (1 if self.graft_tendon else 0)
        add = self.pale.chill_turns + (2 if (self.knee_arrow_turns > 0 or "effects.rf_arrow_to_the_knee" in self.effects) else 0)
        if drop <= 0 and add <= 0:
            return self.ap_costs
        return np.maximum(1, self.ap_costs - drop + add)

    @property
    def body_armor(self) -> int:
        return self.base_body_arm + (self.body.cond if self.body is not None else 0)

    @property
    def body_armor_max(self) -> int:
        return self.base_body_arm_max + (self.body.cond_max if self.body is not None else 0)

    @property
    def head_armor(self) -> int:
        return self.base_head_arm + (self.head.cond if self.head is not None else 0)

    @property
    def head_armor_max(self) -> int:
        return self.base_head_arm_max + (self.head.cond_max if self.head is not None else 0)

    @property
    def hp_pct(self) -> float:
        return self.hp / float(max(1, self.hp_max))

    @property
    def has_shield(self) -> bool:
        return self.off is not None and self.off.is_shield and self.off.cond > 0

    @property
    def is_armed_ranged(self) -> bool:
        return self.main is not None and self.main.is_ranged

    @property
    def is_rooted(self) -> bool:
        return "effects.net" in self.effects or "effects.rooted" in self.effects

    @property
    def is_stunned(self) -> bool:
        return self.stun_turns > 0 or "effects.stunned" in self.effects

    def stat_initiative(self) -> float:
        """Live combat Initiative used for `Dodge` (`0.15 * Init`), matching BB `actor.getInitiative()`."""
        fat_init_m = 1.0
        if "perk.relentless" in self.perks:
            fat_init_m *= 0.50
        if "perk.rf_skirmisher" in self.perks:
            fat_init_m *= 0.50
        fat_pen = float(int(math.floor(float(self.fat) * fat_init_m)))
        # Exact BB `actor.getInitiative()`: `cp.InitiativeMult` (e.g. `effects.distracted` 0.65x) scales `cp.Initiative` BEFORE subtracting equipment stamina & fatigue
        if "effects.distracted" in self.effects and self.distracted_dodge_synced:
            cp_i = float(self.r1_cp_init) + float(self.tempo_init) + float(self.rush_battle_stacks * 5)
            if self.has_centurion_aura and not self.r1_centurion_aura:
                cp_i += 30.0
            elif not self.has_centurion_aura and self.r1_centurion_aura:
                cp_i -= 30.0
            if self.curse_turns > 0:
                cp_i -= 50.0
            cp_m = self._morale_ratio() * 0.65
            if "effects.net" in self.effects or self.is_rooted:
                cp_m *= 0.55
            if "perk.rf_decisive" in self.perks and self.decisive_stacks >= 1:
                cp_m *= 1.15
            if self.daze_turns > 0:
                cp_m *= 0.75
            if self.stagger_turns > 0:
                cp_m *= 0.50
            if self.worn_down_turns > 0 or "effects.rf_worn_down" in self.effects:
                cp_m *= 0.90
            cp_m *= self._injury_stat_mult(5)
            if self.wither_turns > 0 and "undead" not in self.flags:
                cp_m *= 0.75
            eq_pen = float(self.r1_equip_stam) if self.r1_cp_init >= self.base_init else 0.0
            init = float(int(math.floor(cp_i * cp_m + 1e-6))) - eq_pen - fat_pen
            if self.possessed_turns > 0:
                init += 50.0
            if self.infusion_turns > 0:
                init += 75.0
            if self.goblin_poison_turns > 0 and "undead" not in self.flags:
                init -= 30.0
            if "effects.rf_onslaught" in self.effects:
                init += 20.0
            return init
        init = float(self.r1_init_base) - fat_pen + float(self.tempo_init) + float(self.rush_battle_stacks * 5)
        if self.has_centurion_aura and not self.r1_centurion_aura:
            init += 30.0
        elif not self.has_centurion_aura and self.r1_centurion_aura:
            init -= 30.0
        if self.curse_turns > 0:
            init -= 50.0
        init *= self._morale_ratio()
        if "effects.net" in self.effects or self.is_rooted:
            init *= 0.55
        if "perk.rf_decisive" in self.perks and self.decisive_stacks >= 1:
            init *= 1.15
        if "perk.rf_bloodlust" in self.perks and self.bloodlust_stacks > 0:
            init *= 1.0 + 0.15 * float(self.bloodlust_stacks)
        if self.bleed_stacks:
            init *= self.bleed_malus_mult()
        if self.daze_turns > 0:
            init *= 0.75
        if self.stagger_turns > 0:
            init *= 0.50
        if self.worn_down_turns > 0 or "effects.rf_worn_down" in self.effects:
            init *= 0.90
        init *= self._injury_stat_mult(5)
        if self.possessed_turns > 0:
            init += 50.0
        if self.infusion_turns > 0:
            init += 75.0
        if self.goblin_poison_turns > 0 and "undead" not in self.flags:
            init -= 30.0
        if self.wither_turns > 0 and "undead" not in self.flags:
            init *= 0.75
        if "effects.rf_onslaught" in self.effects:
            init += 20.0
        return init

    def _abs_morale_mult(self) -> float:
        if self.morale == MORALE_CONFIDENT:
            return 1.10
        if self.morale == MORALE_WAVERING:
            return 0.90
        if self.morale == MORALE_BREAKING:
            return 0.80
        if self.morale == MORALE_FLEEING:
            return 0.70
        return 1.0

    def melee_skill_mult(self) -> float:
        m = self._abs_morale_mult()
        if "racial.champion" in self.effects:
            m *= 1.15
        if self.battle_fervor_stacks > 0 and self.morale == MORALE_CONFIDENT:
            m *= 1.0 + 0.05 * self.battle_fervor_stacks
        if self.overwhelm_stacks > 0:
            m *= max(0.30, 1.0 - 0.10 * self.overwhelm_stacks)
        if "effects.rf_deep_impact" in self.effects:
            m *= 0.50
        if self.pale.chill_turns > 0:
            m *= 1.0 - self.pale.chill_turns * 0.15
        m *= self._injury_stat_mult(0)
        if self.insect_swarm_turns > 0:
            m *= 0.65
        return m

    def ranged_skill_mult(self) -> float:
        m = self._abs_morale_mult()
        if "racial.champion" in self.effects:
            m *= 1.15
        if self.battle_fervor_stacks > 0 and self.morale == MORALE_CONFIDENT:
            m *= 1.0 + 0.05 * self.battle_fervor_stacks
        if self.overwhelm_stacks > 0:
            m *= max(0.30, 1.0 - 0.10 * self.overwhelm_stacks)
        if "effects.rf_deep_impact" in self.effects:
            m *= 0.50
        m *= self._injury_stat_mult(1)
        if self.insect_swarm_turns > 0:
            m *= 0.65
        return m

    def effective_initiative(self) -> float:
        if "effects.adrenaline" in self.effects:
            return 2000.0 + self.base_init
        return self.stat_initiative()

    def effective_msk_float(self) -> float:
        v = float(self.r1_msk_unbaked) + (10.0 if self.wight_order else 0.0)
        if "perk.rf_strength_in_numbers" in self.perks:
            v += 2.0 * float(self.adj_ally_count - self.r1_sin_allies)
        has_dc = "effects.pale_dead_command_status" in self.effects
        if has_dc and not self.r1_dead_cmd:
            v += 5.0
        elif not has_dc and self.r1_dead_cmd:
            v -= 5.0
        if self.has_pale_banner_aura and not self.r1_pale_banner:
            v += 5.0
        elif not self.has_pale_banner_aura and self.r1_pale_banner:
            v -= 5.0
        if self.fly_swarm_adj > 0 and "undead" not in self.flags:
            v -= 3.0 * self.fly_swarm_adj
        if self.curse_turns > 0:
            v -= 10.0
        if self.weaken_turns > 0:
            v -= float(self.weaken_amt)
        if self.possessed_turns > 0:
            v += float(self.possess_will // 5) if self.possess_will > 0 else 15.0
        if self.cur_round_surge or "effects.bgp_necro_surge" in self.effects:
            v += 5.0
        if "effects.rf_onslaught" in self.effects:
            v += 10.0
        if self.command_buff:
            v += 10.0
        if self.nine_lives_active:
            v += 5.0
        v *= self._morale_stat_mult(self.morale)
        if "racial.champion" in self.effects:
            v *= 1.15
        if self.battle_fervor_stacks > 0 and self.morale == MORALE_CONFIDENT:
            v *= 1.0 + 0.05 * self.battle_fervor_stacks
        if self.overwhelm_stacks > 0:
            v *= max(0.30, 1.0 - 0.10 * self.overwhelm_stacks)
        if "effects.rf_deep_impact" in self.effects:
            v *= 0.50
        if self.pale.chill_turns > 0:
            v *= 1.0 - self.pale.chill_turns * 0.15
        v *= self._injury_stat_mult(0)
        if self.insect_swarm_turns > 0:
            v *= 0.65
        return v

    def effective_msk(self) -> int:
        return max(5, int(math.floor(self.effective_msk_float() + 1e-6)))

    def effective_rsk_float(self) -> float:
        v = float(self.r1_rsk_unbaked)
        if self.pale.chill_turns > 0:
            v *= 1.0 - self.pale.chill_turns * 0.15
        if "perk.rf_strength_in_numbers" in self.perks:
            v += 2.0 * float(self.adj_ally_count - self.r1_sin_allies)
        if "perk.rf_entrenched" in self.perks:
            ent_b = (7 + (self.entrenched_stacks - 1) * 2) if self.entrenched_stacks > 0 else 0
            v += float(ent_b - self.r1_entrenched_bonus)
        if self.curse_turns > 0:
            v -= 10.0
        if self.weaken_turns > 0:
            v -= float(self.weaken_amt)
        if self.cur_round_surge or "effects.bgp_necro_surge" in self.effects:
            v += 5.0
        v *= self._morale_stat_mult(self.morale)
        if "racial.champion" in self.effects:
            v *= 1.15
        if self.battle_fervor_stacks > 0 and self.morale == MORALE_CONFIDENT:
            v *= 1.0 + 0.05 * self.battle_fervor_stacks
        if self.overwhelm_stacks > 0:
            v *= max(0.30, 1.0 - 0.10 * self.overwhelm_stacks)
        if "effects.rf_deep_impact" in self.effects:
            v *= 0.50
        v *= self._injury_stat_mult(1)
        if self.insect_swarm_turns > 0:
            v *= 0.65
        return v

    def effective_rsk(self) -> int:
        return max(5, int(math.floor(self.effective_rsk_float() + 1e-6)))

    def _champion_def_mult(self) -> float:
        if "racial.champion" not in self.effects:
            return 1.0
        if self.base_mdef >= 20 or self.base_rdef >= 20 or (self.base_mdef >= 15 and self.base_rdef >= 15):
            return 1.5625
        return 1.25

    def effective_mdef(self, adj_sw_allies: int = 0, adj_shield_allies: int = 0, adj_enemies: int = 0) -> int:
        v = float(self.r1_mdef_unbaked) + float(self.reach_adv_stacks * 5)
        v += 3 * self.pale.ether_stacks - 5 * self.pale.shaken_stacks
        if self.pale.followers & PALE_FOLLOWER_WIGHT:
            v += 2 * min(3, self.adj_undead_count)
        if self.weaken_turns > 0:
            v -= float(self.weaken_amt)
        if self.has_shield:
            live_sm, _ = self._shield_live_def()
            v += float(live_sm - self.r1_shield_mdef)
        if "perk.dodge" in self.perks or "effects.dodge" in self.effects:
            cur_dodge = 0 if (self.morale == MORALE_FLEEING or self.is_stunned) else int(math.floor(max(0.0, self.stat_initiative()) * 0.15))
            v += float(cur_dodge - self.r1_dodge_bonus)
        if "perk.rf_strength_in_numbers" in self.perks:
            v += 2.0 * float(self.adj_ally_count - self.r1_sin_allies)
        if "perk.rf_survival_instinct" in self.perks:
            si_raw = float(self.si_miss_stacks * 2 + self.si_hit_stacks * 5)
            dm_si = self._champion_def_mult()
            if si_raw > 0.0 and dm_si > 1.01 and not self.has_shield and "effects.dodge" not in self.effects:
                v = (float(self.base_mdef) + si_raw) * dm_si + (v - float(self.r1_mdef_unbaked))
            else:
                v += si_raw * dm_si
        if self.from_all_sides_stacks > 0:
            v -= 5.0 * float(self.from_all_sides_stacks)
        if "effects.pale_bone_break_status" in self.effects:
            v -= 5.0
        if "effects.pale_bound_soul" in self.effects:
            v -= 10.0
        if self.hold_steady_turns > 0:
            v += 10.0
        if self.has_pale_banner_aura and not self.r1_pale_banner:
            v += 5.0
        elif not self.has_pale_banner_aura and self.r1_pale_banner:
            v -= 5.0
        if self.has_immortal_guard_aura and not self.r1_immortal_guard:
            v += 5.0
        elif not self.has_immortal_guard_aura and self.r1_immortal_guard:
            v -= 5.0
        if "effects.pale_living_bond" in self.effects and "undead" not in self.flags:
            if self.adj_former_comrade and not self.r1_living_bond_comrade:
                v += 3.0
            elif not self.adj_former_comrade and self.r1_living_bond_comrade:
                v -= 3.0
        if "trait.pale_legion_discipline" in self.effects:
            v += 3.0 * float(min(3, self.adj_undead_count) - min(3, self.r1_adj_undead_count))
        if "trait.pale_former_comrade" in self.effects:
            if self.adj_living_ally and not self.r1_adj_living_ally:
                v += 3.0
            elif not self.adj_living_ally and self.r1_adj_living_ally:
                v -= 3.0
        if self.fly_swarm_adj > 0 and "undead" not in self.flags:
            v -= 3.0 * self.fly_swarm_adj
        if self.is_rooted:
            # Reforged `net_effect.nut`: MeleeDefenseMult = 0.75 (roots/web remain 0.55)
            v *= 0.75 if ("effects.net" in self.effects and "effects.rooted" not in self.effects and "effects.web" not in self.effects) else 0.55
        if "effects.shieldwall" in self.effects and self.has_shield:
            sw_b = (int(math.floor(self.off.mdef * (1.25 if self.spec_shield else 1.0))) + adj_sw_allies * 5) * self._champion_def_mult()
            v += sw_b
        v *= self._morale_stat_mult(self.morale)
        if self.battle_fervor_stacks > 0 and self.morale == MORALE_CONFIDENT:
            v *= 1.0 + 0.05 * self.battle_fervor_stacks
        if "effects.rf_deep_impact" in self.effects:
            v *= 0.50
        if self.pale.chill_turns > 0:
            v *= 1.0 - self.pale.chill_turns * 0.15
        v *= self._injury_stat_mult(2)
        if self.possessed_turns > 0:
            v += 10.0
        if self.nine_lives_active:
            v += 15.0
        if self.insect_swarm_turns > 0:
            v *= 0.65
        return int(math.floor(v + 1e-6))

    def effective_rdef(self, adj_sw_allies: int = 0, adj_shield_allies: int = 0) -> int:
        v = float(self.r1_rdef_unbaked)
        if self.pale.followers & PALE_FOLLOWER_WIGHT:
            v += 2 * min(3, self.adj_undead_count)
        if self.pale.chill_turns > 0:
            v *= 1.0 - self.pale.chill_turns * 0.15
        if self.has_shield:
            _, live_sr = self._shield_live_def()
            v += float(live_sr - self.r1_shield_rdef)
        if "perk.dodge" in self.perks or "effects.dodge" in self.effects:
            cur_dodge = 0 if (self.morale == MORALE_FLEEING or self.is_stunned) else int(math.floor(max(0.0, self.stat_initiative()) * 0.15))
            v += float(cur_dodge - self.r1_dodge_bonus)
        if "perk.rf_strength_in_numbers" in self.perks:
            v += 2.0 * float(self.adj_ally_count - self.r1_sin_allies)
        if "perk.rf_survival_instinct" in self.perks:
            v += float(self.si_miss_stacks * 2 + self.si_hit_stacks * 5) * self._champion_def_mult()
        if self.from_all_sides_stacks > 0:
            v -= 5.0 * float(self.from_all_sides_stacks)
        if self.hold_steady_turns > 0:
            v += 10.0
        if self.has_immortal_guard_aura and not self.r1_immortal_guard:
            v += 5.0
        elif not self.has_immortal_guard_aura and self.r1_immortal_guard:
            v -= 5.0
        if "perk.rf_entrenched" in self.perks:
            ent_b = (7 + (self.entrenched_stacks - 1) * 2) if self.entrenched_stacks > 0 else 0
            v += float(ent_b - self.r1_entrenched_bonus)
        if self.is_rooted:
            v *= 0.55
        if "effects.shieldwall" in self.effects and self.has_shield:
            sw_b = (int(math.floor(self.off.rdef * (1.25 if self.spec_shield else 1.0))) + adj_sw_allies * 5) * self._champion_def_mult()
            v += sw_b
        v *= self._morale_stat_mult(self.morale)
        if self.battle_fervor_stacks > 0 and self.morale == MORALE_CONFIDENT:
            v *= 1.0 + 0.05 * self.battle_fervor_stacks
        if "effects.rf_deep_impact" in self.effects:
            v *= 0.50
        v *= self._injury_stat_mult(3)
        if self.possessed_turns > 0:
            v += 10.0
        if self.nine_lives_active:
            v += 15.0
        if self.insect_swarm_turns > 0:
            v *= 0.65
        return int(math.floor(v + 1e-6))

    def effective_reach(self, for_defense: bool = False, sk_id: str = "") -> int:
        # Exact Reforged `rf_reach.nut`: only checks `getAttackOfOpportunity() != null` (does NOT zero Reach when stunned or fleeing!)
        if not self.alive or self.is_non_combatant or self.disarm_turns > 0:
            return 0
        if self.main is not None and (self.main.is_ranged or "Musical" in self.main.wep_types):
            return 0
        r = self.reach + self.whirling_death_stacks + (3 if self.sweeping_strikes_active else 0)
        if self.rattled_turns > 0 or "effects.rf_rattled" in self.effects:
            r -= 3
        if "perk.rf_phalanx" in self.perks and self.adj_phalanx_allies > 0:
            # Exact `perk_rf_phalanx.nut` L174 (`ShieldIgnoresDamageTypeRequirement = true`)
            if for_defense or self.has_shield:
                r += self.adj_phalanx_allies
        if self.is_rooted:
            r = int(r * 0.5)
        return max(0, r)

    def is_able_to_aoo(self) -> bool:
        if not self.alive or self.is_non_combatant or self.morale == MORALE_FLEEING or self.is_stunned or self.disarm_turns > 0:
            return False
        if self.main is not None and (self.main.is_ranged or "Musical" in self.main.wep_types):
            return False
        if self.ideal_range >= 2 and "perk.rf_polearm_mastery" not in self.perks:
            # Standard 2-tile polearms without adjacency AOO still project ZoC if 1-2 range
            pass
        return True

    def has_zoc(self) -> bool:
        if not self.alive or self.is_non_combatant or self.morale == MORALE_FLEEING or self.is_stunned or self.disarm_turns > 0:
            return False
        if self.main is not None and (self.main.is_ranged or "Musical" in self.main.wep_types):
            return False
        # Pure 2-tile-only polearms (`min_r == 2`) do not project 1-tile ZoC in BB!
        for sk in self.skills.values():
            if sk.is_atk and not sk.is_ranged and sk.id not in UTILITY_ATTACK_IDS and sk.min_r <= 1 and sk.max_r >= 1:
                return True
        return self.main is None


class _PublicDecisionMaskCM:
    """Zero-allocation reusable context manager for `HeadlessBattle.public_decision_mask`."""
    __slots__ = ("_b",)

    def __init__(self, b: "HeadlessBattle"):
        self._b = b

    def __enter__(self):
        b = self._b
        if b._fog_mask_depth == 0:
            b._clear_decision_caches()
            b.refresh_public_observations()
            b._apply_fog_mask_now()
        b._fog_mask_depth += 1
        return None

    def __exit__(self, exc_type, exc_val, exc_tb):
        b = self._b
        b._fog_mask_depth -= 1
        if b._fog_mask_depth == 0:
            b._clear_decision_caches()
            b._remove_fog_mask_now()
        return False


class _UnmaskedGroundTruthCM:
    """Zero-allocation reusable context manager for `HeadlessBattle._unmasked_ground_truth`."""
    __slots__ = ("_b",)

    def __init__(self, b: "HeadlessBattle"):
        self._b = b

    def __enter__(self):
        b = self._b
        need_toggle = (b._fog_mask_depth > 0 and b._fog_unmask_suspend == 0)
        if need_toggle:
            b._clear_decision_caches()
        b._unmask_stack.append(need_toggle)
        if need_toggle:
            b._fog_unmask_suspend += 1
            b._remove_fog_mask_now()
        return None

    def __exit__(self, exc_type, exc_val, exc_tb):
        b = self._b
        if b._unmask_stack.pop():
            b._clear_decision_caches()
            b.refresh_public_observations()
            b._apply_fog_mask_now()
            b._fog_unmask_suspend -= 1
        return False


_STATIC_MAP_BY_ID: Dict[int, Tuple[list, tuple]] = {}
_STATIC_MAP_CACHE: Dict[tuple, tuple] = {}
_STATIC_MAP_CACHE_MAX = 512


class HeadlessBattle:
    """Self-contained deterministic / seeded tactical battle state."""

    def __init__(self, snap: dict, rng_seed: Optional[int] = None):
        self.snap_key = snap["key"]
        self.kind = snap["kind"]
        self.camp = snap["camp"]
        self.terrain = snap.get("terrain", "plains")
        self.seed = int(rng_seed if rng_seed is not None else snap["seed"])
        self.rng = random.Random(self.seed * 1315423911 + 97531)
        self.ai_rng = random.Random(self.seed * 2654435761 + 12345)

        m = snap["map"]
        self.width = int(m["width"])
        self.height = int(m["height"])
        raw_tiles = m["tiles"]
        n_tiles = len(raw_tiles)
        self.n_tiles = n_tiles

        self.is_night: bool = bool(m.get("isNight") or snap.get("isNight", False))
        rt_id = id(raw_tiles)
        id_hit = _STATIC_MAP_BY_ID.get(rt_id)
        if id_hit is not None and id_hit[0] is raw_tiles:
            cached_geom = id_hit[1]
        else:
            struct_key = (
                self.width,
                self.height,
                n_tiles,
                tuple(
                    (
                        r[0], r[1], r[2], r[3], r[4], r[5], r[6],
                        r[7][0][0], r[7][0][1], r[7][3][0], r[7][3][1],
                        r[8] if len(r) >= 9 else 0,
                    )
                    for r in raw_tiles
                ),
            )
            cached_geom = _STATIC_MAP_CACHE.get(struct_key)
            if cached_geom is None:
                pos_x = np.empty(n_tiles, dtype=np.int32)
                pos_y = np.empty(n_tiles, dtype=np.int32)
                levels = np.empty(n_tiles, dtype=np.int32)
                tile_types = np.empty(n_tiles, dtype=np.int32)
                bad_terrain = np.empty(n_tiles, dtype=np.uint8)
                static_blocked = np.empty(n_tiles, dtype=np.uint8)
                blocks_los = np.empty(n_tiles, dtype=np.uint8)
                hides_entity = np.zeros(n_tiles, dtype=np.uint8)
                neighbors = np.full((n_tiles, 6), -1, dtype=np.int32)
                grid_lookup = np.full((self.width, self.height), -1, dtype=np.int32)

                for idx, row in enumerate(raw_tiles):
                    x, y, lvl, tt, bad, blk, blos = row[0], row[1], row[2], row[3], row[4], row[5], row[6]
                    pos_x[idx] = x
                    pos_y[idx] = y
                    levels[idx] = lvl
                    tile_types[idx] = 15 if tt > 15 else (0 if tt < 0 else tt)
                    bad_terrain[idx] = bad
                    static_blocked[idx] = blk
                    blocks_los[idx] = blos
                    if len(row) >= 9:
                        hides_entity[idx] = int(row[8])
                    grid_lookup[x, y] = idx

                w_m, h_m = self.width, self.height
                for idx, row in enumerate(raw_tiles):
                    nb_list = row[7]
                    for d in range(6):
                        nx, ny = nb_list[d]
                        if 0 <= nx < w_m and 0 <= ny < h_m:
                            neighbors[idx, d] = grid_lookup[nx, ny]

                dist_mat = build_all_pairs_dist(neighbors)
                for arr_ro in (pos_x, pos_y, neighbors, grid_lookup, dist_mat):
                    arr_ro.setflags(write=False)
                dist_rows_py = dist_mat.tolist()
                neighbors_py = tuple(tuple(r6) for r6 in neighbors.tolist())
                cached_geom = (
                    pos_x, pos_y, levels, tile_types, bad_terrain,
                    static_blocked, blocks_los, hides_entity, neighbors, grid_lookup, dist_mat,
                    dist_rows_py, neighbors_py,
                )
                if len(_STATIC_MAP_CACHE) >= _STATIC_MAP_CACHE_MAX:
                    _STATIC_MAP_CACHE.pop(next(iter(_STATIC_MAP_CACHE)))
                _STATIC_MAP_CACHE[struct_key] = cached_geom
            if len(_STATIC_MAP_BY_ID) >= _STATIC_MAP_CACHE_MAX:
                _STATIC_MAP_BY_ID.pop(next(iter(_STATIC_MAP_BY_ID)))
            _STATIC_MAP_BY_ID[rt_id] = (raw_tiles, cached_geom)

        (
            self.pos_x, self.pos_y, _c_lvl, _c_tt, _c_bad,
            _c_blk, _c_blos, _c_hide, self.neighbors,
            self.grid_lookup, self.dist_mat, self._dist_rows_py, self._neighbors_py,
        ) = cached_geom
        self.levels = _c_lvl.copy()
        self.tile_types = _c_tt.copy()
        self.bad_terrain = _c_bad.copy()
        self.static_blocked = _c_blk.copy()
        self.blocks_los = _c_blos.copy()
        self.hides_entity = _c_hide.copy()
        self._los_cache: Dict[Tuple[int, int], bool] = {}
        # Fast native-Python memoryviews for per-battle arrays (avoids numpy scalar boxing & stays synced on live test mutations)
        self._dist_mv = memoryview(self.dist_mat)
        self._levels_mv = memoryview(self.levels)
        self._hides_mv = memoryview(self.hides_entity)
        self._neighbors_mv = memoryview(self.neighbors)
        self._levels_py = self._levels_mv
        self._hides_py = self._hides_mv
        self._hc_cache: Dict[tuple, int] = {}
        self._ed_cache: Dict[tuple, Tuple[float, float]] = {}
        self._pub_info_cache: Optional[dict] = None
        self.cache_stats: Dict[str, int] = {
            "hc_hits": 0, "hc_misses": 0, "ed_hits": 0, "ed_misses": 0,
        }
        self._aura_dirty: bool = True
        self._vis_dirty: bool = True
        self._vis_valid_sides: Set[int] = set()
        self._unmask_stack: List[bool] = []
        self._cm_public_mask = _PublicDecisionMaskCM(self)
        self._cm_unmasked_gt = _UnmaskedGroundTruthCM(self)
        self.occ_actor = np.full(n_tiles, -1, dtype=np.int32)
        self.corpse_actor = np.full(n_tiles, -1, dtype=np.int32)  # dead actor uid on tile, or -2 for PaleShot corpse
        self.corpse_used = np.zeros(n_tiles, dtype=np.uint8)
        self.corpse_max_hp = np.zeros(n_tiles, dtype=np.int32)
        self.corpse_armor = np.zeros(n_tiles, dtype=np.int32)
        self.corpse_is_guard = np.zeros(n_tiles, dtype=np.uint8)
        self.queued_shots: Dict[int, int] = {}
        self._non_guard_corpse_set: Set[int] = set()
        self._any_usable_corpse_set: Set[int] = set()
        self._sorted_non_guard_corpses: Optional[List[int]] = []
        self.hazard_turns = np.zeros(n_tiles, dtype=np.int32)

        self.templates = snap.get("templates", {})
        self.oath = int(snap.get("oath") or (1 if self.kind == "champ" else (2 if self.kind == "scourge" else 0)))
        self.corpse_pool = int(snap.get("corpsePool") or 0)
        self.corpse_shots_used = 0
        has_pale_mentor = self.kind in ("champ", "scourge") or self.oath in (1, 2)
        self.lich_deployed = False
        self.lich_uid = -1
        self.lich_ward_used_round = -1
        self.pending_guard_revive_tile = -1
        self.pending_guard_death_round = -1
        self.pending_self_res: List[Tuple[int, int, int, str, int, int, bool]] = []
        self.soul_chain_marked_uid: int = -1
        self.soul_bind_used: bool = False
        self.last_curse_round = -99
        self.grandmaster_pulsed_round: Dict[int, int] = {}
        self.company_contact: bool = False
        self.contact_tile: int = -1
        self.trace_actions: bool = False
        self.action_trace: List[dict] = []

        self.actors: List[ActorState] = []
        self._long_reach_uids: List[int] = []
        for a_dict in snap["actors"]:
            act = self._build_actor(a_dict, len(self.actors))
            self.actors.append(act)
            if "perk.rf_long_reach" in act.perks:
                self._long_reach_uids.append(act.uid)
            if 0 <= act.tile < n_tiles:
                self.occ_actor[act.tile] = act.uid
        self.init_actor_count: int = len(self.actors)

        # Unbake Round-1 `perk.rf_shield_sergeant` `effects.shieldwall` from snapshotted `mdef`/`rdef`
        # Note: `perk_rf_shield_sergeant.onCombatStarted` adds shieldwall before adjacent allies finish setup (0 adj bonus baked).
        r1_sw_sub: List[Tuple[ActorState, int, int]] = []
        for act in self.actors:
            if "effects.shieldwall" in act.effects and act.has_shield:
                dm = act._champion_def_mult()
                sub_m = int(math.floor(int(math.floor(act.off.mdef * (1.25 if act.spec_shield else 1.0))) * dm))
                sub_r = int(math.floor(int(math.floor(act.off.rdef * (1.25 if act.spec_shield else 1.0))) * dm))
                r1_sw_sub.append((act, sub_m, sub_r))
        for act, sub_m, sub_r in r1_sw_sub:
            act.mdef = max(act.base_mdef, act.mdef - sub_m)
            act.rdef = max(act.base_rdef, act.rdef - sub_r)
            act.r1_mdef_unbaked = max(float(act.base_mdef), act.r1_mdef_unbaked - float(sub_m))
            act.r1_rdef_unbaked = max(float(act.base_rdef), act.r1_rdef_unbaked - float(sub_r))

        # Unbake R1 dynamic adjacency/aura costs & bonuses (`rf_shield_sergeant`, `rf_decanus`, `rf_strength_in_numbers`, `rf_legatus`, `pale_living_bond`)
        for act in self.actors:
            if not act.alive or not (0 <= act.tile < n_tiles):
                continue
            adj_allies0 = 0
            adj_ud0 = 0
            has_liv0 = False
            has_comrade0 = False
            for d_nb in range(6):
                nb = self.neighbors[act.tile, d_nb]
                if nb >= 0 and self.occ_actor[nb] >= 0:
                    oa = self.actors[self.occ_actor[nb]]
                    if oa.alive and oa.side == act.side and oa.uid != act.uid:
                        adj_allies0 += 1
                        if "undead" in oa.flags or oa.is_lich:
                            adj_ud0 += 1
                        else:
                            has_liv0 = True
                        if "trait.pale_former_comrade" in oa.effects:
                            has_comrade0 = True
            act.r1_sin_allies = adj_allies0
            act.r1_adj_undead_count = adj_ud0
            if act.pale.followers & PALE_FOLLOWER_WIGHT:
                act.r1_mdef_unbaked -= 2 * min(3, adj_ud0)
                act.r1_rdef_unbaked -= 2 * min(3, adj_ud0)
            act.r1_adj_living_ally = has_liv0
            act.r1_living_bond_comrade = has_comrade0
            act.r1_dead_cmd = "effects.pale_dead_command_status" in act.effects
            if "effects.pale_battle_boons" in act.effects:
                if "undead" in act.flags or act.is_lich or "PaleRaised" in act.flags:
                    act.r1_pale_banner = any(
                        o.alive and o.side == act.side and o.main is not None and o.main.id == "weapon.pale_battle_standard" and self.tile_dist(act.tile, o.tile) <= 4
                        for o in self.actors
                    )
                if "isChief" in act.flags:
                    act.r1_immortal_guard = any(
                        o.alive and o.side == act.side and o.is_promoted_lich and self.tile_dist(act.tile, o.tile) <= 2
                        for o in self.actors
                    )
            if "effects.rf_legatus_command" in act.effects:
                has_leg0 = any(
                    o.alive and o.side == act.side and "perk.rf_legatus" in o.perks and self.tile_dist(act.tile, o.tile) <= 8
                    for o in self.actors
                )
                if has_leg0:
                    act.r1_legatus_baked = True
                    act.dmg_tot_mult /= 1.10
                    act.recv_tot /= 0.90
            sw_sk = act.skills.get("actives.shieldwall")
            if sw_sk is not None:
                has_dec0 = any(
                    o.alive and o.side == act.side and "perk.rf_decanus" in o.perks and self.tile_dist(act.tile, o.tile) <= 4
                    for o in self.actors
                )
                has_sgt0 = any(
                    o.alive and o.side == act.side and o.uid != act.uid and "perk.rf_shield_sergeant" in o.perks and self.tile_dist(act.tile, o.tile) <= 2
                    for o in self.actors
                )
                if has_dec0 and sw_sk.ap == 0:
                    sw_sk.ap = 4
                elif has_sgt0 and sw_sk.ap == 2:
                    sw_sk.ap = 4
                    sw_sk.fat = sw_sk.fat * 2
                    if sw_sk.base_fat >= 0 and sw_sk.base_fat_mult <= 0.55:
                        sw_sk.base_fat_mult = sw_sk.base_fat_mult * 2.0
            # Unbake R1 `perk.rf_tempo` FatBonusThisTurn? Not active at R1 start (Stacks=0).
            # Note: `rf_marshal` has `perk.rf_poise` / `perk.shield_expert`? Check shield skill fat in `effective_skill_cost`.

        chief_init = next((c for c in self.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
        if chief_init is not None:
            free_chg = (1 if "perk.bgp_necro_mastery" in chief_init.perks else 0) + (
                1 if "perk.bgp_necro_summon_mastery" in chief_init.perks else 0
            )
            self.zombie_free_left = free_chg
            self.skel_free_left = free_chg
        else:
            self.zombie_free_left = 2 if has_pale_mentor else 0
            self.skel_free_left = 2 if has_pale_mentor else 0
        self.summon_charges_left = self.zombie_free_left + self.skel_free_left

        self._sync_actor_arrays()
        self.round = 0
        self._active_persp_side: int = 0
        # Per-battle public FoW observation state (strictly owned by HeadlessBattle, NEVER Policy!)
        self.discovered_uids: Dict[int, Set[int]] = {0: set(), 1: set()}
        self.obs_enemies: Dict[int, Dict[int, dict]] = {0: {}, 1: {}}
        self.pub_disc_alive: Dict[int, int] = {0: 0, 1: 0}
        self.pub_has_undisc: Dict[int, bool] = {0: False, 1: False}
        self._vis_uids_now: Dict[int, Set[int]] = {0: set(), 1: set()}
        self._track_both_sides_obs: bool = True
        self._fog_mask_depth: int = 0
        self._fog_unmask_suspend: int = 0
        self._fog_masked_records: List[Tuple[ActorState, int, int]] = []
        self._fog_saved_tq: Optional[List[int]] = None
        self.refresh_auras()
        self.refresh_public_observations()

        # Telemetry matching mirror_results.jsonl & bench_results.jsonl
        self.turn_queue: List[int] = []
        self.stats = {
            "p_dmg": 0,
            "e_dmg": 0,
            "p_hp_dmg": 0,
            "e_hp_dmg": 0,
            "p_arm_dmg": 0,
            "e_arm_dmg": 0,
            "p_actual": 0,
            "e_actual": 0,
            "p_pole": 0,
            "e_pole": 0,
            "p_bolt": 0,
            "e_bolt": 0,
            "p_bow": 0,
            "e_bow": 0,
            "p_sw": 0,
            "e_sw": 0,
            "p_split_sh": 0,
            "e_split_sh": 0,
            "p_ff": 0,
            "e_ff": 0,
            "p_aoe_ff": 0,
            "p_div_ff": 0,
            "e_aoe_ff": 0,
            "e_div_ff": 0,
            "p_waits": 0,
            "e_waits": 0,
            "p_ce": 0,
            "p_curse": 0,
            "p_cshot": 0,
            "p_raise": 0,
            "p_sum": 0,
            "p_pet_rel": 0,
            "p_reforge": 0,
            "chief_hits": 0,
            "rollout_calls": 0,
            "dual_branch_triggers": 0,
            "slot_matches": 0,
            "fow_particle_queries": 0,
            "fow_vanguard_moves": 0,
            "ranged_charge_waits": 0,
            "asym_qstay_vetoes": 0,
            "action_sig": 0,
            "unit_dmg": {},  # uid -> [hp, arm, kills]
        }

    def _build_actor(self, d: dict, uid: int) -> ActorState:
        tx, ty = int(d["x"]), int(d["y"])
        t_idx = int(self.grid_lookup[tx, ty]) if (0 <= tx < self.width and 0 <= ty < self.height) else 0
        ap_c = d.get("apCosts", [2] * 16)
        fat_c = d.get("fatCosts", [4] * 16)
        ap_arr = np.full(16, 2, dtype=np.int32)
        fat_arr = np.full(16, 4, dtype=np.int32)
        for i, v in enumerate(ap_c[:16]):
            ap_arr[i] = max(1, int(v))
        for i, v in enumerate(fat_c[:16]):
            fat_arr[i] = max(0, int(v))

        p = d["props"]
        b = d.get("baseProps") or d["base"]
        it = d["items"]
        ag = d.get("agent", {})
        skills_map = {}
        for sd in d.get("skills", []):
            sk = SkillState.from_dict(sd)
            skills_map[sk.id] = sk

        perks_set = set(d.get("perks", []))
        effects_set = set(d.get("effects", []))
        flags_set = set(d.get("flags", []))
        raw_vis = int(d.get("vision", 7))
        if self.is_night and "undead" not in flags_set and "special.night" not in effects_set:
            effects_set.add("special.night")
            raw_vis -= 2
        r1_init = _iv(p.get("init"), int(b["init"]) - int(d["fat"]))
        has_dodge = "perk.dodge" in perks_set or "effects.dodge" in effects_set
        r1_dodge = int(math.floor(max(0, r1_init) * 0.15)) if has_dodge else 0
        b_ha = max(0, _iv(b.get("headArm"), 0))
        b_ba = max(0, _iv(b.get("bodyArm"), 0))
        b_ham = max(b_ha, _iv(b.get("headArmMax"), b_ha))
        b_bam = max(b_ba, _iv(b.get("bodyArmMax"), b_ba))
        s_val = 0 if d["side"] == "P" else 1
        main_it = ItemState.from_dict(it.get("main"))
        off_it = ItemState.from_dict(it.get("off"))
        body_it = ItemState.from_dict(it.get("body"))
        head_it = ItemState.from_dict(it.get("head"))
        ammo_it = ItemState.from_dict(it.get("ammo"))
        acc_it = ItemState.from_dict(it.get("acc"))
        bag_its = [ItemState.from_dict(bi) for bi in it.get("bag", []) if bi is not None]

        # Exact Reforged 0.9.3 `armor_stam_mod`, `base_stamina`, `perk.nimble`, and `perk.rf_poise` multipliers!
        arm_stam = abs(body_it.stam_mod if body_it is not None else 0) + abs(head_it.stam_mod if head_it is not None else 0)
        tot_eq_stam = (
            arm_stam
            + abs(main_it.stam_mod if main_it is not None else 0)
            + abs(off_it.stam_mod if off_it is not None else 0)
            + abs(acc_it.stam_mod if acc_it is not None else 0)
        )
        fat_max_v = max(1, int(d["fatMax"]))
        base_stam_v = int(b.get("stam") or (fat_max_v + tot_eq_stam))
        nim_hp, nim_arm = 1.0, 1.0
        if "perk.nimble" in perks_set:
            nim_thr = max(15.0, 0.15 * float(base_stam_v))
            nim_over = max(0.0, float(arm_stam) - nim_thr)
            nim_hp = min(1.0, 0.50 + (nim_over ** 1.23) * 0.01)
            nim_arm = min(1.0, 0.75 + (nim_over ** 1.23) * 0.01)
        poi_hp, poi_arm = 1.0, 1.0
        if "perk.rf_poise" in perks_set:
            poi_thr = max(35.0, 0.30 * float(base_stam_v))
            poi_over = max(0.0, float(arm_stam) - poi_thr)
            poi_hp = min(1.0, 0.70 + (poi_over ** 1.23) * 0.01)
            poi_arm = min(1.0, 0.80 + (poi_over ** 1.23) * 0.01)
        init_mor = int(d.get("morale", MORALE_STEADY))
        spec_sh = bool(p["specShield"])
        r1_sh_m, r1_sh_r = 0, 0
        if off_it is not None and off_it.is_shield and off_it.cond > 0:
            sm0 = 1.25 if spec_sh else 1.0
            if "effects.shieldwall" in effects_set:
                rf0 = 1.0
            else:
                rf0 = max(0.0, 1.0 - (0.25 if spec_sh else 0.50) * (int(d["fat"]) / float(max(1, fat_max_v))))
            r1_sh_m = int(math.floor(int(math.floor(off_it.mdef * rf0)) * sm0))
            r1_sh_r = int(math.floor(int(math.floor(off_it.rdef * rf0)) * sm0))

        # Exact BB `actor.getInitiative()`: `cp.Initiative` MINUS equipped `StaminaModifier` (even on undead whose `fatMax == bStam`!)
        stam_init_pen = max(tot_eq_stam, base_stam_v - fat_max_v)
        r1_init_eff = max(0, r1_init - stam_init_pen) if r1_init >= int(b["init"]) else r1_init
        r1_dodge = int(math.floor(max(0, r1_init_eff) * 0.15)) if ("perk.dodge" in perks_set or "effects.dodge" in effects_set) else 0
        fat_init_m0 = 1.0
        if "perk.relentless" in perks_set:
            fat_init_m0 *= 0.50
        if "perk.rf_skirmisher" in perks_set:
            fat_init_m0 *= 0.50
        r1_init_base_v = r1_init_eff + int(round(int(d["fat"]) * fat_init_m0))
        p_reach_v = int(p["reach"])
        w_reach_v = main_it.reach if (main_it is not None and main_it.is_melee) else 0
        base_body_r = max(1, p_reach_v - w_reach_v) if p_reach_v > 0 else 2
        if "undead" in flags_set or init_mor == MORALE_IGNORE:
            r1_mor_m = 1.0
        elif init_mor == MORALE_CONFIDENT:
            r1_mor_m = 1.10
        elif init_mor == MORALE_WAVERING:
            r1_mor_m = 0.90
        elif init_mor == MORALE_BREAKING:
            r1_mor_m = 0.80
        elif init_mor == MORALE_FLEEING:
            r1_mor_m = 0.70
        else:
            r1_mor_m = 1.0
        r1_champ_sk = 1.15 if "racial.champion" in effects_set else 1.0
        pale = PaleCombatState.from_snapshot(d.get("paleCombat", {}), effects_set)
        if pale.ghost:
            flags_set.update(("undead", "ghost"))
            ap_arr.fill(2)

        def _unbake_r1_stat(cur_v: int, base_v: int, mult_v: float) -> float:
            if abs(mult_v - 1.0) < 1e-6:
                return float(cur_v)
            if int(math.floor(base_v * mult_v + 1e-6)) == cur_v:
                return float(base_v)
            cand = int(math.ceil(cur_v / mult_v - 1e-9))
            if int(math.floor(cand * mult_v + 1e-6)) == cur_v:
                return float(cand)
            return float(cur_v) / mult_v

        wight_order = "effects.pale_wight_order" in effects_set
        weaken_turns = int(d.get("wkTurns", 0))
        weaken_amt = int(d.get("wkPenalty", 0)) if weaken_turns > 0 else 0
        r1_msk_ub = _unbake_r1_stat(int(p["msk"]), int(b["msk"]), r1_mor_m * r1_champ_sk)
        r1_msk_ub += weaken_amt - (10 if wight_order else 0)
        r1_rsk_ub = _unbake_r1_stat(int(p["rsk"]), int(b["rsk"]), r1_mor_m * r1_champ_sk) + weaken_amt
        r1_mdef_ub = _unbake_r1_stat(int(p["mdef"]), int(b["mdef"]), r1_mor_m) + weaken_amt
        r1_rdef_ub = _unbake_r1_stat(int(p["rdef"]), int(b["rdef"]), r1_mor_m)
        if pale.chill_turns:
            unchill = 1.0 / (1.0 - min(2, pale.chill_turns) * 0.15)
            r1_msk_ub *= unchill
            r1_rsk_ub *= unchill
            r1_mdef_ub *= unchill
            r1_rdef_ub *= unchill
        r1_mdef_ub += 5 * pale.shaken_stacks - 3 * pale.ether_stacks
        return ActorState(
            uid=uid,
            orig_id=int(d["id"]),
            slot=int(d.get("slot", -1)),
            faction=int(d["faction"]),
            side=s_val,
            name=str(d["name"]),
            cls=str(d["cls"]),
            tile=t_idx,
            xp=int(d.get("xp", 200)),
            morale=init_mor,
            max_morale=int(d.get("maxMorale", MORALE_CONFIDENT)),
            hp=int(d["hp"]),
            hp_max=max(1, int(d["hpMax"])),
            ap=int(d["ap"]),
            ap_max=max(1, int(d["apMax"])),
            fat=int(d["fat"]),
            fat_max=fat_max_v,
            fat_rec=max(5, int(d.get("fatRec", 15))),
            vision=max(1, raw_vis),
            ideal_range=max(1, int(d.get("idealRange", 1))),
            ap_costs=ap_arr,
            fat_costs=fat_arr,
            lvl_ap=int(d.get("lvlAP", 1)),
            lvl_fat=int(d.get("lvlFat", 4)),
            max_trav_lvl=3 if pale.ghost else max(1, int(d.get("maxTravLvl", 1))),
            flags=flags_set,
            will=int(d.get("will", 0)),
            nimble_mult=nim_hp,
            base_msk=int(b["msk"]),
            base_rsk=int(b["rsk"]),
            base_mdef=int(b["mdef"]),
            base_rdef=int(b["rdef"]),
            base_brav=int(b["brav"]),
            base_init=int(b["init"]),
            msk=int(p["msk"]),
            rsk=int(p["rsk"]),
            mdef=int(p["mdef"]),
            rdef=int(p["rdef"]),
            brav=int(p["brav"]),
            dmg_min=int(p["dmgMin"]),
            dmg_max=int(p["dmgMax"]),
            dmg_reg_mult=float(p["dmgRegMult"]),
            dmg_arm_mult=float(p["dmgArmMult"]),
            dmg_tot_mult=float(p["dmgTotMult"]),
            melee_mult=float(p["meleeMult"]),
            ranged_mult=float(p["rangedMult"]),
            dir_mult=float(p["dirMult"]),
            dir_add=float(p["dirAdd"]),
            dir_melee_add=float(p["dirMeleeAdd"]),
            dir_ranged_add=float(p["dirRangedAdd"]),
            head_chance=int(p["headChance"]),
            head_mult=float(p["headMult"]),
            fat_dealt_mult=float(p["fatDealtMult"]),
            reach=int(p["reach"]),
            off_ri=int(p["offRI"]),
            def_ri=int(p["defRI"]),
            bonus_ra=int(p["bonusRA"]),
            aff_reach=bool(p["affReach"]),
            surr_bonus=float(p["surrBonus"]),
            surr_def=float(p["surrDef"]),
            recv_tot=float(p["recvTot"]),
            recv_reg=float(p["recvReg"]),
            recv_arm=float(p["recvArm"]),
            recv_melee=float(p["recvMelee"]),
            recv_ranged=float(p["recvRanged"]),
            reroll_def=int(p["rerollDef"]),
            imm_stun=bool(p["immStun"]),
            imm_root=bool(p["immRoot"]),
            imm_kb=bool(p["immKB"]),
            imm_disarm=bool(p["immDisarm"]),
            imm_bleed=bool(p["immBleed"]),
            imm_daze=bool(p["immDaze"]),
            aff_dying=bool(p["affDying"]),
            aff_fleeing=bool(p["affFleeing"]),
            tgt_attr=float(p["tgtAttr"]),
            spec_shield=bool(p["specShield"]),
            main=main_it,
            off=off_it,
            body=body_it,
            head=head_it,
            ammo=ammo_it,
            acc=acc_it,
            bag=bag_its,
            perks=perks_set,
            effects=effects_set,
            skills=skills_map,
            wight_order=wight_order,
            pale=pale,
            weaken_turns=weaken_turns,
            weaken_amt=weaken_amt,
            prey_turns=int(d.get("preyT", 0)),
            weaken_cast_round=int(d.get("round", 1)) if (weaken := skills_map.get("actives.pale_weaken")) is not None and weaken.used else -1,
            agent_cls=str(ag.get("cls", "military_melee_agent")),
            flank_mult=float(ag.get("flankMult", 1.0)),
            multi_opp_mult=float(ag.get("multiOppMult", 1.25)),
            form_mult=float(ag.get("formMult", 1.2)),
            def_mult=float(ag.get("defMult", 1.0)),
            prefer_wait=bool(ag.get("preferWait", False)),
            prefer_careful=bool(ag.get("preferCareful", False)),
            ranged_tgt_mult=float(ag.get("rangedTgtMult", 1.0)),
            pale_leader=int(d.get("paleLeader") or 0),
            base_head_arm=b_ha,
            base_head_arm_max=b_ham,
            base_body_arm=b_ba,
            base_body_arm_max=b_bam,
            r1_dodge_bonus=r1_dodge,
            r1_morale=init_mor,
            r1_shield_mdef=r1_sh_m,
            r1_shield_rdef=r1_sh_r,
            r1_init_base=r1_init_base_v,
            r1_cp_init=r1_init,
            r1_equip_stam=stam_init_pen,
            r1_msk_unbaked=r1_msk_ub,
            r1_rsk_unbaked=r1_rsk_ub,
            r1_mdef_unbaked=r1_mdef_ub,
            r1_rdef_unbaked=r1_rdef_ub,
            r1_legatus_dmg=("effects.rf_legatus_command" in effects_set and float(p["dmgTotMult"]) > 1.05),
            r1_legatus_recv=("effects.rf_legatus_command" in effects_set and float(p["recvTot"]) < 0.95),
            r1_centurion_aura="effects.rf_centurion_command" in effects_set,
            r1_curse="effects.bgp_curse_of_ages" in effects_set,
            base_body_reach=base_body_r,
            base_stamina=base_stam_v,
            armor_stam_mod=arm_stam,
            nimble_hp_mult=nim_hp,
            nimble_arm_mult=nim_arm,
            poise_hp_mult=poi_hp,
            poise_arm_mult=poi_arm,
            res_any=bool(p.get("resAny", False)),
            res_phys=bool(p.get("resPhys", False)),
            init_vis=bool(d.get("vis", True)),
            orig_side=s_val,
            is_non_combatant=(
                str(d.get("cls") or "") in ("mortar", "greenskin_catapult")
                or (float(p["recvTot"]) <= 0.0 and int(d["hpMax"]) >= 5000)
            ),
            is_lich=(bool(d.get("isLich", False)) or ("pale_lich" in flags_set)),
            is_promoted_lich=(
                (bool(d.get("isLich", False)) or ("pale_lich" in flags_set))
                and (
                    "effects.pale_barrow_dread" in effects_set
                    or "bgp_eternal_guard" in flags_set
                    or "effects.pale_dead_command" in effects_set
                    or str(d.get("cls") or "") == "pale_lich"
                )
            ),
        )

    def mark_aura_dirty(self):
        self._aura_dirty = True

    def mark_vis_dirty(self):
        self._vis_dirty = True
        self._vis_valid_sides.clear()

    def _clear_decision_caches(self):
        if self._hc_cache:
            self._hc_cache.clear()
        if self._ed_cache:
            self._ed_cache.clear()
        self._pub_info_cache = None

    def mark_pos_dirty(self):
        self._aura_dirty = True
        self._vis_dirty = True
        self._vis_valid_sides.clear()
        self._clear_decision_caches()

    def set_actor_vision(self, actor: ActorState, new_vision: int):
        nv = max(1, int(new_vision))
        if actor.vision != nv:
            actor.vision = nv
            self.mark_vis_dirty()

    def _mark_bush_reveal(self, actor: ActorState):
        prev = actor.revealed_in_bush_round
        actor.revealed_in_bush_round = self.round
        if prev != self.round and 0 <= actor.tile < self.n_tiles and self._hides_mv[actor.tile] != 0:
            self.mark_vis_dirty()

    def clone_for_rollout(self, rng_seed: int, ai_rng_seed: Optional[int] = None) -> "HeadlessBattle":
        """Create an isolated battle clone sharing immutable map arrays & static LoS cache for CRN rollouts."""
        b = copy.copy(self)
        b.rng = random.Random(int(rng_seed))
        if ai_rng_seed is None:
            b.ai_rng = random.Random(int(rng_seed) * 2654435761 + 12345)
        else:
            b.ai_rng = random.Random(int(ai_rng_seed))
        b.occ_actor = self.occ_actor.copy()
        b.actor_side = self.actor_side.copy()
        b.actor_has_zoc = self.actor_has_zoc.copy()
        b.corpse_actor = self.corpse_actor.copy()
        b.corpse_used = self.corpse_used.copy()
        b.corpse_max_hp = self.corpse_max_hp.copy()
        b.corpse_armor = self.corpse_armor.copy()
        b.corpse_is_guard = self.corpse_is_guard.copy()
        b.queued_shots = dict(self.queued_shots)
        b._non_guard_corpse_set = set(self._non_guard_corpse_set)
        b._any_usable_corpse_set = set(self._any_usable_corpse_set)
        b._sorted_non_guard_corpses = None if self._sorted_non_guard_corpses is None else list(self._sorted_non_guard_corpses)
        b.hazard_turns = self.hazard_turns.copy()
        b.pending_self_res = list(self.pending_self_res)
        b.grandmaster_pulsed_round = dict(self.grandmaster_pulsed_round)
        b.action_trace = []
        b.discovered_uids = {0: set(self.discovered_uids[0]), 1: set(self.discovered_uids[1])}
        b.obs_enemies = {
            0: {k: dict(v) for k, v in self.obs_enemies[0].items()},
            1: {k: dict(v) for k, v in self.obs_enemies[1].items()},
        }
        b.pub_disc_alive = dict(self.pub_disc_alive)
        b.pub_has_undisc = dict(self.pub_has_undisc)
        b._vis_uids_now = {0: set(self._vis_uids_now[0]), 1: set(self._vis_uids_now[1])}
        b._vis_valid_sides = set(self._vis_valid_sides)
        b._fog_mask_depth = 0
        b._fog_unmask_suspend = 0
        b._fog_masked_records = []
        b._fog_saved_tq = None
        b._unmask_stack = []
        b._cm_public_mask = _PublicDecisionMaskCM(b)
        b._cm_unmasked_gt = _UnmaskedGroundTruthCM(b)
        b._hc_cache = {}
        b._ed_cache = {}
        b._pub_info_cache = None
        b.cache_stats = {
            "hc_hits": 0, "hc_misses": 0, "ed_hits": 0, "ed_misses": 0,
        }
        b._long_reach_uids = list(self._long_reach_uids)
        b.stats = {k: ({uk: list(uv) for uk, uv in v.items()} if k == "unit_dmg" else v) for k, v in self.stats.items()}
        b.turn_queue = list(self.turn_queue)
        cloned_actors: List[ActorState] = []
        for a in self.actors:
            c = copy.copy(a)
            c.pale = copy.copy(a.pale)
            c.flags = set(a.flags)
            c.perks = set(a.perks)
            c.effects = set(a.effects)
            c.bleed_stacks = list(a.bleed_stacks)
            c.vanquisher_tiles = set(a.vanquisher_tiles)
            c.hit_enemies_reach = set(a.hit_enemies_reach)
            c.form_visited_tiles = set(a.form_visited_tiles)
            c.exploit_opponents = set(a.exploit_opponents)
            c.pattern_recog = dict(a.pattern_recog)
            c.formidable_unregistered = set(a.formidable_unregistered)
            c.sweeping_strikes_targets = set(a.sweeping_strikes_targets)
            c.injuries = set(a.injuries)
            c.skills = {sk_k: copy.copy(sk_v) for sk_k, sk_v in a.skills.items()}
            if a.main is not None:
                c.main = copy.copy(a.main)
            if a.off is not None:
                c.off = copy.copy(a.off)
            if a.body is not None:
                c.body = copy.copy(a.body)
            if a.head is not None:
                c.head = copy.copy(a.head)
            if a.ammo is not None:
                c.ammo = copy.copy(a.ammo)
            if a.acc is not None:
                c.acc = copy.copy(a.acc)
            c.bag = [copy.copy(bi) for bi in a.bag]
            if hasattr(a, "_turn_visited_tiles"):
                c._turn_visited_tiles = set(a._turn_visited_tiles)
            cloned_actors.append(c)
        b.actors = cloned_actors
        b.mark_pos_dirty()
        return b

    def clone_for_public_search(
        self,
        rng_seed: int,
        ai_rng_seed: Optional[int] = None,
        sample_fog_belief: bool = False,
    ) -> "HeadlessBattle":
        """Clone strictly the publicly visible battle state for zero-FoW-leakage search rollouts.

        Must be called inside `public_decision_mask()` (or when hidden foes are already masked):
        permanently strips every private field of masked hidden enemies and opponent-side fog tables
        so hidden enemy coordinates/stats/counts can never influence candidate evaluation (FoW 4/4 PASS).
        When `sample_fog_belief=True` and `pub_has_undisc[p_side]` is True (R1-R4 fog), samples a
        strictly-public belief reinforcement wave cloned ONLY from currently visible enemies onto
        unoccupied dark fog tiles so rollouts never hallucinate an empty battlefield under fog.
        """
        b = self.clone_for_rollout(rng_seed=rng_seed, ai_rng_seed=ai_rng_seed)
        p_side = getattr(self, "_active_persp_side", 0)
        opp_side = 1 - p_side
        had_undisc_public = bool(self.pub_has_undisc.get(p_side, False))
        disc_pub = self.discovered_uids.get(p_side, set())
        masked_uids: Set[int] = set()
        if self._fog_mask_depth > 0 and self._fog_unmask_suspend == 0 and self._fog_masked_records:
            masked_uids = {rec[0].uid for rec in self._fog_masked_records}
        # Strip BOTH currently masked hidden enemies AND any dead enemy that was never publicly discovered
        strip_uids = set(masked_uids)
        for a in b.actors:
            if a.side != 0 and not a.alive and a.uid not in disc_pub:
                strip_uids.add(a.uid)
        if strip_uids:
            for uid in strip_uids:
                a = b.actors[uid]
                if 0 <= a.tile < b.n_tiles and b.occ_actor[a.tile] == uid:
                    b.occ_actor[a.tile] = -1
                b.actor_has_zoc[uid] = 0
                a.alive = False
                a.is_non_combatant = True
                a.hp = 0
                a.hp_max = 0
                a.body = None
                a.head = None
                a.main = None
                a.off = None
                a.ammo = None
                a.acc = None
                a.bag.clear()
                a.cls = ""
                a.tile = -1
                a.is_turn_done = True
                a.flags.clear()
                a.perks.clear()
                a.effects.clear()
                a.skills.clear()
            b.turn_queue = [uid for uid in b.turn_queue if uid not in strip_uids and b.actors[uid].alive]

        # Strictly-public Belief-State Fog Sampling (uses ZERO private hidden-enemy data -> 100% FoW 4/4 invariant)
        if sample_fog_belief and had_undisc_public and b.round <= 4:
            vis_e = [a for a in b.actors if a.alive and not a.is_non_combatant and a.side != 0]
            my_alive = [a for a in b.actors if a.alive and not a.is_non_combatant and a.side == 0]
            if vis_e and my_alive:
                my_core = sum(1 for a in my_alive if not a.is_summon)
                is_zombie_front = any("zombie" in u.cls.lower() for u in vis_e) and not any(u.cls == "necromancer" for u in vis_e)
                target_tot = int(round(my_core * (2.1 if is_zombie_front else 1.75)))
                n_belief = max(4 if is_zombie_front else 3, min(9, target_tot - len(vis_e)))
                if n_belief > 0:
                    # Pick unoccupied tiles outside Side-0 vision near the visible enemy rear
                    e_cx = sum(int(b.pos_x[e.tile]) for e in vis_e) / float(len(vis_e))
                    e_cy = sum(int(b.pos_y[e.tile]) for e in vis_e) / float(len(vis_e))
                    m_cx = sum(int(b.pos_x[m.tile]) for m in my_alive) / float(len(my_alive))
                    m_cy = sum(int(b.pos_y[m.tile]) for m in my_alive) / float(len(my_alive))
                    vx, vy = e_cx - m_cx, e_cy - m_cy
                    cand_fog_tiles: List[Tuple[float, int]] = []
                    for t in range(b.n_tiles):
                        if b.occ_actor[t] >= 0 or b.static_blocked[t] != 0:
                            continue
                        if any(b.tile_dist(t, m.tile) <= max(1, m.vision) + max(0, int(b.levels[m.tile]) - int(b.levels[t])) for m in my_alive):
                            continue
                        tx, ty = float(b.pos_x[t]), float(b.pos_y[t])
                        proj = (tx - e_cx) * vx + (ty - e_cy) * vy
                        d_ec = math.hypot(tx - e_cx, ty - e_cy)
                        if d_ec <= 11.0:
                            cand_fog_tiles.append((d_ec - (0.50 if proj >= 0 else -0.50), t))
                    if cand_fog_tiles:
                        cand_fog_tiles.sort(key=lambda x: x[0])
                        top_pool = [t for _, t in cand_fog_tiles[: max(n_belief * 3, 20)]]
                        b_rng = random.Random((int(rng_seed) ^ 0x4B1D9F) & 0x7FFFFFFF)
                        b_rng.shuffle(top_pool)
                        chosen_ts = top_pool[:n_belief]
                        # Public faction-archetype rear-guard belief prior (reads ONLY `vis_e`, ZERO private fog data!)
                        vis_sorted = sorted(
                            vis_e,
                            key=lambda u: (u.hp_max + u.body_armor_max + u.head_armor_max, u.msk + u.rsk, u.uid),
                            reverse=True,
                        )
                        elite_pool = vis_sorted[: max(1, (len(vis_sorted) + 1) // 2)]
                        is_zombie_front = any("zombie" in u.cls.lower() for u in vis_e) and not any(u.cls == "necromancer" for u in vis_e)
                        for b_idx, ft in enumerate(chosen_ts):
                            proto = elite_pool[b_rng.randrange(len(elite_pool))]
                            nf = copy.copy(proto)
                            nf.uid = len(b.actors)
                            nf.tile = ft
                            nf.flags = set(proto.flags)
                            nf.perks = set(proto.perks)
                            nf.effects = set(proto.effects)
                            nf.bleed_stacks = []
                            nf.vanquisher_tiles = set()
                            nf.hit_enemies_reach = set()
                            nf.form_visited_tiles = set()
                            nf.exploit_opponents = set()
                            nf.pattern_recog = {}
                            nf.formidable_unregistered = set()
                            nf.sweeping_strikes_targets = set()
                            nf.injuries = set()
                            nf.skills = {sk_k: copy.copy(sk_v) for sk_k, sk_v in proto.skills.items()}
                            nf.main = copy.copy(proto.main) if proto.main is not None else None
                            nf.off = copy.copy(proto.off) if proto.off is not None else None
                            nf.body = copy.copy(proto.body) if proto.body is not None else None
                            nf.head = copy.copy(proto.head) if proto.head is not None else None
                            nf.ammo = copy.copy(proto.ammo) if proto.ammo is not None else None
                            nf.acc = copy.copy(proto.acc) if proto.acc is not None else None
                            nf.bag = [copy.copy(bi) for bi in proto.bag]
                            if is_zombie_front and b_idx == 0:
                                # Public undead-camp prior: rear fog likely holds a Necromancer raiser
                                nf.cls = "necromancer"
                                nf.hp_max = 95
                                nf.hp = 95
                                nf.mdef = 15
                                nf.rdef = 15
                                nf.ap_max = 9
                                nf.skills["actives.raise_undead"] = SkillState(
                                    "actives.raise_undead", "raise_undead", 5, 10, 1, 9, 4,
                                    False, False, False, False, False, 0.0, 0, 0, False, False, False, False, 0, False
                                )
                            elif is_zombie_front and b_idx <= 5:
                                # Public undead-camp prior: 2H Fallen Hero heavy guards behind front zombies
                                nf.cls = "rf_zombie_hero"
                                nf.hp_max = 185
                                nf.hp = 185
                                nf.msk = max(nf.msk, 75)
                                nf.mdef = max(nf.mdef, 12)
                                nf.dmg_min = 75
                                nf.dmg_max = 100
                                nf.perks.add("perk.battle_forged")
                                nf.perks.add("perk.rf_sweeping_strikes")
                                nf.off = None
                                nf.main = ItemState.from_dict({
                                    "id": "weapon.greataxe_prior", "script": "weapons/greataxe",
                                    "isMelee": True, "is2H": True, "rMin": 1, "rMax": 1,
                                    "dmgMin": 75, "dmgMax": 100, "armMult": 1.45, "dirMult": 0.45,
                                    "wepTypes": ["Axe"],
                                })
                                b._rebuild_weapon_skills(nf)
                                if nf.body is None:
                                    nf.body = ItemState.from_dict({"id": "armor.fallen_hero_prior", "cond": 240, "condMax": 240})
                                else:
                                    nf.body.cond_max = max(nf.body.cond_max, 240)
                                    nf.body.cond = nf.body.cond_max
                                if nf.head is None:
                                    nf.head = ItemState.from_dict({"id": "helmet.fallen_hero_prior", "cond": 220, "condMax": 220})
                                else:
                                    nf.head.cond_max = max(nf.head.cond_max, 220)
                                    nf.head.cond = nf.head.cond_max
                            else:
                                # General rear-guard elite prior (+30% HP/armor/skill on fog beliefs)
                                nf.hp_max = max(nf.hp_max, int(round(nf.hp_max * 1.30)))
                                nf.hp = nf.hp_max
                                nf.msk = nf.msk + 10
                                nf.mdef = nf.mdef + 6
                                if nf.body is not None and nf.body.cond_max > 0:
                                    nf.body.cond_max = int(round(nf.body.cond_max * 1.30))
                                    nf.body.cond = nf.body.cond_max
                                if nf.head is not None and nf.head.cond_max > 0:
                                    nf.head.cond_max = int(round(nf.head.cond_max * 1.30))
                                    nf.head.cond = nf.head.cond_max
                            nf.fat = 0
                            nf.is_turn_done = False
                            nf.wait_spent = False
                            b.actors.append(nf)
                            if "perk.rf_long_reach" in nf.perks:
                                b._long_reach_uids.append(nf.uid)
                            b.actor_side = np.append(b.actor_side, np.int8(nf.side))
                            b.actor_has_zoc = np.append(b.actor_has_zoc, np.int8(1 if nf.has_zoc() else 0))
                            b.occ_actor[ft] = nf.uid
                            b.turn_queue.append(nf.uid)
                        b.init_actor_count = len(b.actors)

        # Clear opponent-side private fog tables so hidden enemy observations never leak into rollouts
        b.discovered_uids[opp_side] = set()
        b.obs_enemies[opp_side] = {}
        b.pub_disc_alive[opp_side] = 0
        b.pub_has_undisc[opp_side] = False
        b.mark_pos_dirty()
        b.refresh_auras(force=True)
        b.refresh_public_observations(force=True)
        return b

    def refresh_auras(self, force: bool = False):
        """Recompute Putrid Fly Swarm, Soul Jade, Reforged Command/Sergeant/Phalanx, and Pale Living Bond auras."""
        if not force and not self._aura_dirty:
            return
        self._clear_decision_caches()
        actors = self.actors
        neighbors_mv = self._neighbors_mv
        occ = self.occ_actor
        dist_mv = self._dist_mv
        cur_round = self.round

        fly_sides: Set[int] = set()
        r1_pale_banner_sides: Set[int] = set()
        echo_leaders: List[ActorState] = []
        doom_leaders: List[ActorState] = []
        legatus_list: List[ActorState] = []
        centurion_list: List[ActorState] = []
        decanus_list: List[ActorState] = []
        shield_sgts: List[ActorState] = []
        pale_banners: List[ActorState] = []
        pale_liches: List[ActorState] = []
        n_actors = len(actors)
        phalanx_cap = [False] * n_actors
        for a in actors:
            if a.r1_pale_banner:
                r1_pale_banner_sides.add(a.side)
            if not a.alive:
                continue
            perks = a.perks
            if "perk.bgp_necro_fly_swarm" in perks:
                fly_sides.add(a.side)
            pl = a.pale_leader
            if pl == 1:
                echo_leaders.append(a)
            elif pl == 3:
                doom_leaders.append(a)
            if "perk.rf_legatus" in perks:
                legatus_list.append(a)
            if "perk.rf_centurion" in perks:
                centurion_list.append(a)
            if "perk.rf_decanus" in perks:
                decanus_list.append(a)
            if "perk.rf_shield_sergeant" in perks:
                shield_sgts.append(a)
            if a.main is not None and a.main.id == "weapon.pale_battle_standard":
                pale_banners.append(a)
            if a.is_promoted_lich:
                pale_liches.append(a)
            if (
                a.has_shield
                and a.main is not None
                and not a.main.is_2h
                and (a.off is None or "buckler" not in a.off.id)
            ) or any(sid in PIERCING_MELEE_SKILL_IDS for sid in a.skills):
                phalanx_cap[a.uid] = True

        has_leg = bool(legatus_list)
        has_cent = bool(centurion_list)
        has_dec = bool(decanus_list)
        has_sgt = bool(shield_sgts)
        has_pbn = bool(pale_banners)
        has_plc = bool(pale_liches)
        has_echo = bool(echo_leaders)
        has_doom = bool(doom_leaders)

        for a in actors:
            if not a.alive:
                a.fly_swarm_adj = 0
                a.has_echo_aura = False
                a.has_doom_aura = False
                a.cur_round_surge = False
                a.has_legatus_aura = False
                a.has_centurion_aura = False
                a.has_decanus_aura = False
                a.has_shield_sergeant_aura = False
                a.adj_ally_count = 0
                a.adj_phalanx_allies = 0
                a.adj_undead_ally = False
                a.adj_undead_count = 0
                a.adj_living_ally = False
                a.adj_confident_living = False
                a.adj_former_comrade = False
                continue

            a.cur_round_surge = a.surge_round == cur_round
            t = a.tile
            a_side = a.side
            opp_side = 1 - a_side
            a_flags = a.flags
            a_effects = a.effects
            fly_cnt = 0
            ally_cnt = 0
            phalanx_cnt = 0
            adj_ud = False
            adj_ud_cnt = 0
            adj_liv = False
            adj_conf_liv = False
            adj_comr = False
            check_fly = ("undead" not in a_flags and opp_side in fly_sides)
            for d in range(6):
                nb = neighbors_mv[t, d]
                if nb >= 0:
                    oid = int(occ[nb])
                    if oid >= 0:
                        oa = actors[oid]
                        if not oa.alive:
                            continue
                        if oa.side == a_side:
                            ally_cnt += 1
                            if phalanx_cap[oid]:
                                phalanx_cnt += 1
                            oa_flags = oa.flags
                            if "undead" in oa_flags or oa.is_lich:
                                adj_ud_cnt += 1
                                if oa.cls == "player":
                                    adj_ud = True
                            else:
                                adj_liv = True
                                if oa.morale == MORALE_CONFIDENT:
                                    adj_conf_liv = True
                            if "trait.pale_former_comrade" in oa.effects:
                                adj_comr = True
                        elif check_fly:
                            oa_flags = oa.flags
                            if (
                                (oa.is_summon and "undead" in oa_flags)
                                or oa.is_lich
                                or "bgp_necro_minion" in oa_flags
                                or "pale_perm_undead" in oa_flags
                            ):
                                fly_cnt += 1
            a.fly_swarm_adj = fly_cnt
            a.adj_ally_count = ally_cnt
            a.adj_phalanx_allies = phalanx_cnt
            a.adj_undead_ally = adj_ud
            a.adj_undead_count = adj_ud_cnt
            a.adj_living_ally = adj_liv
            a.adj_confident_living = adj_conf_liv
            a.adj_former_comrade = adj_comr

            # Reforged Roman Command & Shield Sergeant auras (O(1); honor live `effects.rf_legatus_command` presence!)
            a.has_legatus_aura = (
                "effects.rf_legatus_command" in a_effects
                or (has_leg and any(ldr.side == a_side and dist_mv[t, ldr.tile] <= 8 for ldr in legatus_list))
            )
            a.has_centurion_aura = (
                has_cent
                and "effects.rf_centurion_command" in a_effects
                and any(ldr.side == a_side and dist_mv[t, ldr.tile] <= 6 for ldr in centurion_list)
            )
            a.has_decanus_aura = (
                has_dec
                and "effects.rf_decanus_command" in a_effects
                and any(ldr.side == a_side and dist_mv[t, ldr.tile] <= 4 for ldr in decanus_list)
            )
            a.has_shield_sergeant_aura = (
                has_sgt
                and any(sgt.side == a_side and sgt.uid != a.uid and dist_mv[t, sgt.tile] <= 2 for sgt in shield_sgts)
            )
            a.has_pale_banner_aura = (
                has_pbn
                and a_side in r1_pale_banner_sides
                and "effects.pale_battle_boons" in a_effects
                and ("undead" in a_flags or a.is_lich or "PaleRaised" in a_flags)
                and any(bn.side == a_side and dist_mv[t, bn.tile] <= 4 for bn in pale_banners)
            )
            a.has_immortal_guard_aura = (
                has_plc
                and "effects.pale_battle_boons" in a_effects
                and "isChief" in a_flags
                and any(lc.side == a_side and dist_mv[t, lc.tile] <= 2 for lc in pale_liches)
            )

            # Aura 1 (`执念共鸣`): +8% outgoing damage within 2 tiles of friendly PaleLeader==1
            a.has_echo_aura = has_echo and any(
                ldr.side == a_side and dist_mv[t, ldr.tile] <= 2 for ldr in echo_leaders
            )

            # Aura 3 (`死兆导引`): debuffed enemy within 3 tiles of hostile PaleLeader==3 gets Doom Mark
            has_debuff = a.curse_turns > 0 or a.weaken_turns > 0 or a.shot_mark_turns > 0
            a.has_doom_aura = "effects.pale_doom_mark" in a_effects or (
                has_doom and has_debuff and any(ldr.side != a_side and dist_mv[t, ldr.tile] <= 3 for ldr in doom_leaders)
            )
        self._aura_dirty = False

    def _sync_corpse_index_tile(self, tile_idx: int):
        if tile_idx < 0 or tile_idx >= self.n_tiles:
            return
        any_ok = (self.corpse_used[tile_idx] == 0 and self.corpse_actor[tile_idx] != -1)
        ng_ok = any_ok and (self.corpse_is_guard[tile_idx] == 0)
        if any_ok:
            self._any_usable_corpse_set.add(tile_idx)
        else:
            self._any_usable_corpse_set.discard(tile_idx)
        was_ng = tile_idx in self._non_guard_corpse_set
        if ng_ok != was_ng:
            if ng_ok:
                self._non_guard_corpse_set.add(tile_idx)
            else:
                self._non_guard_corpse_set.discard(tile_idx)
            self._sorted_non_guard_corpses = None

    def rebuild_corpse_index(self):
        self._non_guard_corpse_set.clear()
        self._any_usable_corpse_set.clear()
        for t in range(self.n_tiles):
            if self.corpse_used[t] == 0 and self.corpse_actor[t] != -1:
                self._any_usable_corpse_set.add(t)
                if self.corpse_is_guard[t] == 0:
                    self._non_guard_corpse_set.add(t)
        self._sorted_non_guard_corpses = sorted(self._non_guard_corpse_set)

    def get_usable_corpse_tiles(self) -> List[int]:
        """Return ascending tile indices of usable non-guard corpses in O(1) (bit-identical to `0..n_tiles-1` scan)."""
        if self._sorted_non_guard_corpses is None:
            self._sorted_non_guard_corpses = sorted(self._non_guard_corpse_set)
        return self._sorted_non_guard_corpses

    def has_usable_corpse(self, tile_idx: int, allow_guard: bool = False) -> bool:
        return (tile_idx in self._any_usable_corpse_set) if allow_guard else (tile_idx in self._non_guard_corpse_set)

    def place_corpse_shot_at(self, tile_idx: int):
        if tile_idx < 0 or tile_idx >= self.n_tiles:
            return
        if self.has_usable_corpse(tile_idx, allow_guard=True):
            self.queued_shots[tile_idx] = self.queued_shots.get(tile_idx, 0) + 1
            return
        self.corpse_actor[tile_idx] = -2  # PaleShot corpse sentinel
        self.corpse_used[tile_idx] = 0
        self.corpse_max_hp[tile_idx] = 100
        self.corpse_armor[tile_idx] = 0
        self.corpse_is_guard[tile_idx] = 0
        self._sync_corpse_index_tile(tile_idx)

    def consume_corpse_at(self, tile_idx: int):
        if tile_idx < 0 or tile_idx >= self.n_tiles:
            return
        self.corpse_used[tile_idx] = 1
        self.corpse_actor[tile_idx] = -1
        self.corpse_max_hp[tile_idx] = 0
        self.corpse_armor[tile_idx] = 0
        self.corpse_is_guard[tile_idx] = 0
        self._sync_corpse_index_tile(tile_idx)
        q = self.queued_shots.get(tile_idx, 0)
        if q > 0:
            if q <= 1:
                self.queued_shots.pop(tile_idx, None)
            else:
                self.queued_shots[tile_idx] = q - 1
            self.place_corpse_shot_at(tile_idx)

    def trigger_grandmaster_pulse(self, caster: ActorState):
        if "perk.bgp_necro_grandmaster" not in caster.perks:
            return
        if self.grandmaster_pulsed_round.get(caster.uid) == self.round:
            return
        self.grandmaster_pulsed_round[caster.uid] = self.round
        for u in self.actors:
            if u.alive and u.side == caster.side and "undead" in u.flags and self.tile_dist(caster.tile, u.tile) <= 4:
                heal = 10 if ("pale_perm_undead" in u.flags and self._has_aura2_near(u)) else 8
                u.hp = min(u.hp_max, u.hp + heal)
                u.surge_round = self.round
                u.cur_round_surge = True

    def _has_aura2_near(self, unit: ActorState) -> bool:
        return any(
            ldr.alive and ldr.side == unit.side and ldr.pale_leader == 2 and self.tile_dist(unit.tile, ldr.tile) <= 2
            for ldr in self.actors
        )

    def apply_flesh_of_iron(self, caster: ActorState, minion: ActorState, skip_if_present: bool = False):
        """Grant `20 + floor(W/4)` flat temporary Head & Body armor in `BaseProperties` (absorbed before equipped armor)."""
        if "perk.bgp_necro_flesh_of_iron" not in caster.perks:
            return
        if skip_if_present and minion.base_body_arm_max > 0:
            return
        w = max(0, caster.will if caster.will > 0 else caster.brav - 20)
        bonus = 20 + (w // 4)
        minion.base_head_arm += bonus
        minion.base_head_arm_max += bonus
        minion.base_body_arm += bonus
        minion.base_body_arm_max += bonus

    def restore_flat_armor(self, actor: ActorState, amount: int = 14):
        """Restore flat armor on Head & Body (`restoreFlatArmor`): temporary `base_*_arm` up to cap first, overflow into equipped item."""
        if amount <= 0:
            return
        for base_attr, base_max_attr, slot_attr in (
            ("base_head_arm", "base_head_arm_max", "head"),
            ("base_body_arm", "base_body_arm_max", "body"),
        ):
            rem = amount
            b_cur = getattr(actor, base_attr)
            b_max = getattr(actor, base_max_attr)
            if b_cur < b_max:
                gain = min(rem, b_max - b_cur)
                setattr(actor, base_attr, b_cur + gain)
                rem -= gain
            if rem > 0:
                it = getattr(actor, slot_attr)
                if it is not None and it.cond < it.cond_max:
                    it.cond = min(it.cond_max, it.cond + rem)

    def _damage_part_armor(self, target: ActorState, is_head: bool, dmg: int) -> int:
        """Subtract armor damage from `BaseProperties.Armor` (temporary/natural) FIRST, then equipped item (`Condition`)."""
        if dmg <= 0:
            return 0
        rem = dmg
        dealt = 0
        if is_head:
            if target.base_head_arm > 0:
                b_hit = min(target.base_head_arm, rem)
                target.base_head_arm -= b_hit
                rem -= b_hit
                dealt += b_hit
            if rem > 0 and target.head is not None and target.head.cond > 0:
                i_hit = min(target.head.cond, rem)
                target.head.cond -= i_hit
                dealt += i_hit
        else:
            if target.base_body_arm > 0:
                b_hit = min(target.base_body_arm, rem)
                target.base_body_arm -= b_hit
                rem -= b_hit
                dealt += b_hit
            if rem > 0 and target.body is not None and target.body.cond > 0:
                i_hit = min(target.body.cond, rem)
                target.body.cond -= i_hit
                dealt += i_hit
        return dealt

    def cast_throw_dirt(self, actor: ActorState, sk: SkillState, target: ActorState) -> bool:
        """Execute `actives.throw_dirt` / `actives.rf_pocket_sand_skill` (`effects.distracted`: 0.65x Dmg & 0.65x Init)."""
        with self._unmasked_ground_truth():
            if not actor.alive or not target.alive or sk.rem_uses == 0:
                return False
            self._mark_bush_reveal(actor)
            if sk.rem_uses > 0:
                sk.rem_uses -= 1
            if self.trace_actions and self.round <= 4:
                self.record_trace(actor, "skill", sk.id, target.tile)
            resist_c = 50 if target.res_any else (33 if target.res_phys else 0)
            if resist_c == 0 or self.rng.randint(1, 100) > resist_c:
                target.distracted_turns = 1
                target.effects.add("effects.distracted")
            return True

    def _sync_actor_arrays(self):
        m = len(self.actors)
        self.actor_side = np.empty(m, dtype=np.int32)
        self.actor_has_zoc = np.empty(m, dtype=np.uint8)
        for a in self.actors:
            self.actor_side[a.uid] = a.side
            self.actor_has_zoc[a.uid] = 1 if a.has_zoc() else 0

    def update_zoc_flag(self, a: ActorState):
        self.actor_has_zoc[a.uid] = 1 if a.has_zoc() else 0

    def _static_los_clear(self, src_tile: int, dst_tile: int, dist_val: int) -> bool:
        """Static map-geometry LoS raycast (cached per `(src_tile, dst_tile)` pair; distance already checked <= vision)."""
        if dist_val <= 1:
            return True
        key = (src_tile, dst_tile)
        cached = self._los_cache.get(key)
        if cached is not None:
            return cached
        res = bool(
            has_line_of_sight(
                src_tile, dst_tile, dist_val,
                self.dist_mat, self.pos_x, self.pos_y, self.levels, self.blocks_los, self.grid_lookup
            )
        )
        self._los_cache[key] = res
        return res

    def is_tile_visible_to_side(self, tile_idx: int, viewer_side: int = 0) -> bool:
        if tile_idx < 0 or tile_idx >= self.n_tiles:
            return False
        levels_mv = self._levels_mv
        dist_mv = self._dist_mv
        t_lvl = levels_mv[tile_idx]
        for a in self.actors:
            if not a.alive or a.side != viewer_side:
                continue
            at = a.tile
            diff_l = levels_mv[at] - t_lvl
            eff_vis = (a.vision if a.vision > 1 else 1) + (diff_l if diff_l > 0 else 0)
            d = dist_mv[at, tile_idx]
            if d <= eff_vis and self._static_los_clear(at, tile_idx, d):
                return True
        return False

    def _is_actor_visible_to_orig_side(self, foe: ActorState, orig_viewer_side: int) -> bool:
        if not foe.alive:
            return False
        if foe.orig_side == orig_viewer_side:
            return True
        vis_ov = getattr(foe, "live_vis_override", None)
        if vis_ov is not None and orig_viewer_side == 0:
            return bool(vis_ov)
        if not self._vis_dirty and orig_viewer_side in self._vis_valid_sides and not foe.is_non_combatant:
            return foe.uid in self._vis_uids_now[orig_viewer_side]
        f_tile = foe.tile
        dist_mv = self._dist_mv
        if self._hides_mv[f_tile] != 0 and foe.revealed_in_bush_round != self.round:
            return any(
                a.alive and a.orig_side == orig_viewer_side and dist_mv[a.tile, f_tile] <= 1
                for a in self.actors
            )
        levels_mv = self._levels_mv
        e_lvl = levels_mv[f_tile]
        for a in self.actors:
            if not a.alive or a.orig_side != orig_viewer_side:
                continue
            at = a.tile
            diff_l = levels_mv[at] - e_lvl
            eff_vis = (a.vision if a.vision > 1 else 1) + (diff_l if diff_l > 0 else 0)
            d = dist_mv[at, f_tile]
            if d <= eff_vis and self._static_los_clear(at, f_tile, d):
                return True
        return False

    def is_visible_to_player(self, foe: ActorState) -> bool:
        """Exact BB + Reforged Fog-of-War (`IsVisibleForPlayer && !isHiddenToPlayer()`), including bush stealth & night/helm vision."""
        if foe.side == 0:
            return True
        p_side = self._active_persp_side
        vis_ov = getattr(foe, "live_vis_override", None)
        if vis_ov is not None and p_side == 0:
            return bool(vis_ov)
        if not self._vis_dirty and p_side in self._vis_valid_sides and foe.alive and not foe.is_non_combatant:
            return foe.uid in self._vis_uids_now[p_side]
        f_tile = foe.tile
        dist_mv = self._dist_mv
        if self._hides_mv[f_tile] != 0 and foe.revealed_in_bush_round != self.round:
            return any(a.alive and a.side == 0 and dist_mv[a.tile, f_tile] <= 1 for a in self.actors)
        levels_mv = self._levels_mv
        e_lvl = levels_mv[f_tile]
        for a in self.actors:
            if not a.alive or a.side != 0:
                continue
            at = a.tile
            diff_l = levels_mv[at] - e_lvl
            eff_vis = (a.vision if a.vision > 1 else 1) + (diff_l if diff_l > 0 else 0)
            d = dist_mv[at, f_tile]
            if d <= eff_vis and self._static_los_clear(at, f_tile, d):
                return True
        return False

    def eff_vision(self, src_tile: int, dst_tile: int, base_vision: int) -> int:
        """Compute effective BB vision including positive high-ground elevation bonus `max(0, L_src - L_dst)`."""
        diff_l = self._levels_mv[src_tile] - self._levels_mv[dst_tile]
        return (base_vision if base_vision > 1 else 1) + (diff_l if diff_l > 0 else 0)

    def _is_actor_visible_to_viewers(self, foe: ActorState, orig_viewer_side: int, viewers: List[ActorState]) -> bool:
        vis_ov = getattr(foe, "live_vis_override", None)
        if vis_ov is not None and orig_viewer_side == 0:
            return bool(vis_ov)
        f_tile = foe.tile
        dist_mv = self._dist_mv
        if self._hides_mv[f_tile] != 0 and foe.revealed_in_bush_round != self.round:
            for a in viewers:
                if dist_mv[a.tile, f_tile] <= 1:
                    return True
            return False
        levels_mv = self._levels_mv
        e_lvl = levels_mv[f_tile]
        los_cache = self._los_cache
        for a in viewers:
            at = a.tile
            diff_l = levels_mv[at] - e_lvl
            eff_vis = (a.vision if a.vision > 1 else 1) + (diff_l if diff_l > 0 else 0)
            d = dist_mv[at, f_tile]
            if d <= eff_vis:
                if d <= 1:
                    return True
                key = (at, f_tile)
                los_ok = los_cache.get(key)
                if los_ok is None:
                    los_ok = bool(
                        has_line_of_sight(
                            at, f_tile, d,
                            self.dist_mat, self.pos_x, self.pos_y, self.levels, self.blocks_los, self.grid_lookup
                        )
                    )
                    los_cache[key] = los_ok
                if los_ok:
                    return True
        return False

    def refresh_public_observations(self, force: bool = False):
        """Update persistent per-side `discovered_uids` & `obs_enemies` strictly from ground-truth LoS/stealth."""
        if self._fog_mask_depth > 0 and self._fog_unmask_suspend == 0:
            return
        sides_to_scan = (0, 1) if self._track_both_sides_obs else (0,)
        if force:
            self._los_cache.clear()
        elif not self._vis_dirty and all(s in self._vis_valid_sides for s in sides_to_scan):
            return
        cur_r = max(1, self.round)
        actors = self.actors
        dist_mv = self._dist_mv
        levels_mv = self._levels_mv
        hides_mv = self._hides_mv
        n_tiles = self.n_tiles
        for orig_v in sides_to_scan:
            viewers = [a for a in actors if a.alive and a.orig_side == orig_v]
            disc_set = self.discovered_uids[orig_v]
            obs_map = self.obs_enemies[orig_v]
            vis_now: Set[int] = set()
            disc_alive = 0
            has_undisc = False
            alive_disc_uids: Set[int] = set()
            for e in actors:
                if not e.alive or e.is_non_combatant or e.orig_side == orig_v:
                    continue
                if self._is_actor_visible_to_viewers(e, orig_v, viewers):
                    vis_now.add(e.uid)
                    disc_set.add(e.uid)
                    rec_e = obs_map.get(e.uid)
                    if rec_e is not None:
                        rec_e["last_seen_tile"] = e.tile
                        rec_e["last_seen_round"] = cur_r
                        rec_e["is_ranged"] = e.is_armed_ranged
                        rec_e["has_shield"] = e.has_shield
                        rec_e["cleared_last_tile"] = False
                    else:
                        obs_map[e.uid] = {
                            "uid": e.uid,
                            "cls": e.cls,
                            "last_seen_tile": e.tile,
                            "last_seen_round": cur_r,
                            "is_ranged": e.is_armed_ranged,
                            "has_2h": bool(e.main is not None and e.main.is_2h and not e.is_armed_ranged),
                            "has_shield": e.has_shield,
                            "is_caster": any(
                                sid in e.skills
                                for sid in ("actives.raise_undead", "actives.horror", "actives.miasma", "actives.insect_swarm", "actives.root")
                            ),
                            "ideal_range": max(1, e.ideal_range),
                            "ap_max": e.ap_max,
                            "move_ap": int(e.ap_costs[0]) if len(e.ap_costs) > 0 else 2,
                            "cleared_last_tile": False,
                        }
                if e.uid in disc_set:
                    disc_alive += 1
                    alive_disc_uids.add(e.uid)
                else:
                    has_undisc = True

            for oid in list(obs_map.keys()):
                if oid not in alive_disc_uids:
                    obs_map.pop(oid, None)
                elif oid not in vis_now and not obs_map[oid]["cleared_last_tile"]:
                    lst = obs_map[oid]["last_seen_tile"]
                    if 0 <= lst < n_tiles and hides_mv[lst] == 0:
                        t_lvl = levels_mv[lst]
                        seen_clear = False
                        for a in viewers:
                            at = a.tile
                            diff_l = levels_mv[at] - t_lvl
                            ev = (a.vision if a.vision > 1 else 1) + (diff_l if diff_l > 0 else 0)
                            d_al = dist_mv[at, lst]
                            if d_al <= ev and self._static_los_clear(at, lst, d_al):
                                seen_clear = True
                                break
                        if seen_clear:
                            obs_map[oid]["cleared_last_tile"] = True

            self._vis_uids_now[orig_v] = vis_now
            self.pub_disc_alive[orig_v] = disc_alive
            self.pub_has_undisc[orig_v] = has_undisc
            self._vis_valid_sides.add(orig_v)
        self._vis_dirty = False

    def get_public_hostile_info(self) -> dict:
        """Return Reforged-isomorphic public hostile observations for the active perspective side (`0` or `1`)."""
        in_dec = (self._fog_mask_depth > 0 and self._fog_unmask_suspend == 0)
        if in_dec and self._pub_info_cache is not None:
            return self._pub_info_cache
        p_side = getattr(self, "_active_persp_side", 0)
        if in_dec:
            vis_e = [e for e in self.actors if e.alive and not e.is_non_combatant and e.side != 0]
        else:
            vis_e = [e for e in self.actors if e.alive and not e.is_non_combatant and e.side != 0 and self.is_visible_to_player(e)]
        disc_alive = max(len(vis_e), int(self.pub_disc_alive.get(p_side, len(vis_e))))
        fog_disc = max(0, disc_alive - len(vis_e))
        res_info = {
            "vis_enemies": vis_e,
            "vis_uids": {e.uid for e in vis_e},
            "disc_alive": disc_alive,
            "fog_discovered": fog_disc,
            "has_undiscovered": bool(self.pub_has_undisc.get(p_side, False)),
            "obs_enemies": self.obs_enemies.get(p_side, {}),
        }
        if in_dec:
            self._pub_info_cache = res_info
        return res_info

    def _apply_fog_mask_now(self):
        self._fog_masked_records.clear()
        hidden_uids: Set[int] = set()
        p_side = getattr(self, "_active_persp_side", 0)
        vis_set = self._vis_uids_now.get(p_side)
        for e in self.actors:
            if e.alive and e.side != 0:
                is_vis = (e.uid in vis_set) if vis_set is not None else self.is_visible_to_player(e)
                if not is_vis:
                    hidden_uids.add(e.uid)
                    self._fog_masked_records.append((e, e.tile, int(self.actor_has_zoc[e.uid])))
                    e.alive = False
                    if 0 <= e.tile < self.n_tiles and self.occ_actor[e.tile] == e.uid:
                        self.occ_actor[e.tile] = -1
                    self.actor_has_zoc[e.uid] = 0
        self._fog_saved_tq = list(self.turn_queue)
        if hidden_uids:
            self.turn_queue = [uid for uid in self.turn_queue if uid not in hidden_uids]

    def _remove_fog_mask_now(self):
        if self._fog_saved_tq is not None:
            self.turn_queue = [uid for uid in self._fog_saved_tq if self.actors[uid].alive or any(r[0].uid == uid for r in self._fog_masked_records)]
            self._fog_saved_tq = None
        for e, t_idx, zoc_v in self._fog_masked_records:
            if e.hp > 0:
                e.alive = True
                if 0 <= t_idx < self.n_tiles and self.occ_actor[t_idx] == -1:
                    self.occ_actor[t_idx] = e.uid
                self.actor_has_zoc[e.uid] = zoc_v
        self._fog_masked_records.clear()

    def public_decision_mask(self):
        """Mask all non-visible enemies from `actors`, `occ_actor`, `actor_has_zoc`, and `turn_queue` during AI evaluation."""
        return self._cm_public_mask

    def _unmasked_ground_truth(self):
        """Temporarily restore full ground-truth state inside physics execution methods, then refresh observations & re-mask."""
        return self._cm_unmasked_gt

    def get_hostiles_num(self) -> int:
        pub = self.get_public_hostile_info()
        return int(pub["disc_alive"])

    def tile_dist(self, t1: int, t2: int) -> int:
        return self._dist_rows_py[t1][t2]

    def zoc_count_at(self, tile_idx: int, side: int) -> int:
        cnt = 0
        levels_py = self._levels_py
        my_lvl = levels_py[tile_idx]
        occ = self.occ_actor
        actors = self.actors
        has_zoc = self.actor_has_zoc
        for nb in self._neighbors_py[tile_idx]:
            if nb < 0 or abs(levels_py[nb] - my_lvl) > 1:
                continue
            aid = int(occ[nb])
            if aid >= 0 and actors[aid].side != side and has_zoc[aid] == 1:
                cnt += 1
        return cnt

    def adj_sw_allies(self, a: ActorState, at_tile: Optional[int] = None) -> int:
        t = a.tile if at_tile is None else at_tile
        cnt = 0
        occ = self.occ_actor
        actors = self.actors
        a_uid = a.uid
        a_side = a.side
        for nb in self._neighbors_py[t]:
            if nb < 0:
                continue
            oid = int(occ[nb])
            if oid >= 0 and oid != a_uid:
                oa = actors[oid]
                if oa.alive and oa.side == a_side and "effects.shieldwall" in oa.effects and oa.has_shield:
                    cnt += 1
        return cnt

    def adj_shield_allies(self, a: ActorState, at_tile: Optional[int] = None) -> int:
        t = a.tile if at_tile is None else at_tile
        cnt = 0
        occ = self.occ_actor
        actors = self.actors
        a_uid = a.uid
        a_side = a.side
        for nb in self._neighbors_py[t]:
            if nb < 0:
                continue
            oid = int(occ[nb])
            if oid >= 0 and oid != a_uid:
                oa = actors[oid]
                if oa.alive and oa.side == a_side and oa.has_shield:
                    cnt += 1
        return cnt

    def surrounded_count(self, target: ActorState, extra_attacker: Optional[ActorState] = None, extra_tile: Optional[int] = None) -> int:
        if extra_attacker is not None and extra_tile is None:
            extra_tile = extra_attacker.tile
        t = target.tile
        levels_py = self._levels_py
        t_lvl = levels_py[t]
        occ = self.occ_actor
        actors = self.actors
        has_zoc_arr = self.actor_has_zoc
        t_side = target.side
        ext_uid = extra_attacker.uid if extra_attacker is not None else -1
        cnt = 0
        extra_counted = False
        for nb in self._neighbors_py[t]:
            if nb < 0 or abs(levels_py[nb] - t_lvl) > 1:
                continue
            if extra_attacker is not None and extra_tile == nb:
                cnt += 1
                extra_counted = True
                continue
            oid = int(occ[nb])
            if oid >= 0 and oid != ext_uid:
                oa = actors[oid]
                if oa.alive and oa.side != t_side and (has_zoc_arr[oid] == 1 or ("effects.net" in oa.effects and oa.has_zoc())):
                    cnt += 1
        if extra_attacker is not None and not extra_counted and extra_tile is not None:
            if self._dist_rows_py[extra_tile][t] == 1 and abs(levels_py[extra_tile] - t_lvl) <= 1:
                cnt += 1
        # Exact Reforged `actor.nut:getSurroundedCount`: enemies at dist==2 with `perk.rf_long_reach` & ZoC & LoS also count!
        if self._long_reach_uids:
            dist_row_t = self._dist_rows_py[t]
            for lr_uid in self._long_reach_uids:
                oa = actors[lr_uid]
                if not oa.alive or oa.side == t_side or oa.is_non_combatant:
                    continue
                if not (oa.has_zoc() or has_zoc_arr[lr_uid] == 1):
                    continue
                oa_t = extra_tile if (lr_uid == ext_uid and extra_tile is not None) else oa.tile
                if dist_row_t[oa_t] == 2 and abs(levels_py[oa_t] - t_lvl) <= 1:
                    cnt += 1
        return max(0, cnt - 1)

    def has_usable_ammo(self, a: ActorState, wep: Optional[ItemState] = None) -> bool:
        w = a.main if wep is None else wep
        if w is None or not w.is_ranged:
            return False
        if w.ammo_max > 0:
            return w.ammo > 0
        if (w.is_xbow or w.is_firearm) and w.is_loaded:
            return True
        if not w.is_bow and not w.is_xbow and not w.is_firearm:
            return True
        if a.ammo is not None and a.ammo.ammo > 0:
            return True
        for bi in a.bag:
            if bi.ammo_max > 0 and not bi.is_ranged and bi.ammo > 0:
                return True
        return False

    def record_trace(self, actor: ActorState, kind: str, skill_id: str, dest_tile: int):
        if not self.trace_actions or self.round > 4:
            return
        dx = int(self.pos_x[dest_tile]) if 0 <= dest_tile < self.n_tiles else -1
        dy = int(self.pos_y[dest_tile]) if 0 <= dest_tile < self.n_tiles else -1
        self.action_trace.append({
            "round": self.round,
            "side": actor.side,
            "faction": actor.faction,
            "slot": actor.slot,
            "uid": actor.uid,
            "orig_id": actor.orig_id,
            "name": actor.name,
            "cls": actor.cls,
            "is_lich": actor.is_lich,
            "is_summon": actor.is_summon,
            "kind": kind,
            "skill_id": skill_id,
            "from_x": int(self.pos_x[actor.tile]),
            "from_y": int(self.pos_y[actor.tile]),
            "dest_x": dx,
            "dest_y": dy,
        })

    def field_brothers(self) -> List[ActorState]:
        """Exact port of `S.fieldBrothers()` (`formation_ai.nut:13-17`)."""
        return [
            b for b in self.actors
            if b.alive and b.side == 0 and b.faction == 1 and not b.is_summon and not b.is_lich
        ]

    def formation_group(self, brothers: Optional[List[ActorState]] = None) -> Tuple[int, List[int]]:
        """Exact port of `S.formationGroup(brothers)` (`formation_ai.nut:109-126`)."""
        bros = self.field_brothers() if brothers is None else brothers
        if not bros:
            return -1, []
        anchor = -1
        best_count = 0
        best_total = 100000
        for bro in bros:
            t = bro.tile
            cnt = 0
            tot = 0
            for other in bros:
                d = self.tile_dist(t, other.tile)
                if d <= 3:
                    cnt += 1
                tot += d
            if cnt > best_count or (cnt == best_count and tot < best_total):
                anchor = t
                best_count = cnt
                best_total = tot
        tiles = [bro.tile for bro in bros if self.tile_dist(anchor, bro.tile) <= 3]
        return anchor, tiles

    def enemy_beside_tile(self, tile_idx: int, side: int = 0) -> int:
        """Exact port of `S.enemyBesideBrother` (`formation_ai.nut:25-33`)."""
        t_lvl = self.levels[tile_idx]
        for d in range(6):
            nb = self.neighbors[tile_idx, d]
            if nb < 0 or abs(self.levels[nb] - t_lvl) > 1:
                continue
            oid = self.occ_actor[nb]
            if oid >= 0:
                foe = self.actors[oid]
                if foe.alive and foe.side != side:
                    return int(nb)
        return -1

    def check_and_mark_company_contact(self):
        """Exact port of `S.noteFormationContact` + `sortBehaviors` contact scan (`formation_ai.nut:35-78, 166-195`)."""
        bros = self.field_brothers()
        if not bros:
            self.company_contact = True
            return
        # Gen 63 (#6B): Dynamic scout-clearance reset in Rounds 1-5 when early vanguard hounds die
        # while >= 4 active enemies remain >= 4 hexes from our formation and zero allies are in melee contact.
        if self.company_contact and self.round <= 5:
            any_contact = any(self.enemy_beside_tile(bro.tile, 0) >= 0 for bro in bros)
            if not any_contact:
                any_contact = any(
                    u.alive and u.side == 0 and u.faction == 2 and "undead" in u.flags and self.enemy_beside_tile(u.tile, 0) >= 0
                    for u in self.actors
                )
            if not any_contact:
                _, g_tiles = self.formation_group(bros)
                act_e = [e for e in self.actors if e.alive and e.side != 0 and e.morale != 0 and (self.round > 2 or self.is_visible_to_player(e))]
                if len(act_e) >= 4 and g_tiles:
                    min_front = min((self.tile_dist(gt, e.tile) for gt in g_tiles for e in act_e), default=99)
                    if min_front >= 4:
                        self.company_contact = False
        if self.company_contact:
            return
        for bro in bros:
            ct = self.enemy_beside_tile(bro.tile, 0)
            if ct >= 0:
                self.company_contact = True
                self.contact_tile = ct
                return
        anchor, _ = self.formation_group(bros)
        if anchor >= 0:
            for u in self.actors:
                if not u.alive or u.side != 0 or u.faction != 2 or u.is_lich or "undead" not in u.flags:
                    continue
                if self.tile_dist(u.tile, anchor) <= 5:
                    ct = self.enemy_beside_tile(u.tile, 0)
                    if ct >= 0:
                        self.company_contact = True
                        self.contact_tile = ct
                        return

    def effective_skill_cost(self, a: ActorState, sk: SkillState, add_tiles: int = 0, dest_tile: int = -1) -> Tuple[int, int]:
        ap_c = sk.ap
        # Rotation & Footwork override `getFatigueCost()` to constant FatigueCost (ignoring FatigueEffectMult / perks!)
        is_fixed_fat = sk.id in ("actives.rotation", "actives.footwork")
        fat_c = sk.fat if (is_fixed_fat or a.uses_fatigue()) else 0
        tot_moved = a.tiles_moved_this_turn + add_tiles

        # 0a. Reforged `effects.rf_decanus_command` (0 AP Shieldwall within 4 tiles of Decanus)
        fat_mult = 1.0
        if sk.id == "actives.shieldwall":
            if dest_tile >= 0 and dest_tile != a.tile:
                has_dec = "effects.rf_decanus_command" in a.effects and any(
                    o.alive and o.side == a.side and "perk.rf_decanus" in o.perks and self.tile_dist(dest_tile, o.tile) <= 4
                    for o in self.actors
                )
                has_sgt = any(
                    o.alive and o.side == a.side and o.uid != a.uid
                    and (o.faction == a.faction or o.faction == 0 or a.faction == 0)
                    and "perk.rf_shield_sergeant" in o.perks and self.tile_dist(dest_tile, o.tile) <= 2
                    for o in self.actors
                )
            else:
                has_dec = a.has_decanus_aura
                has_sgt = a.has_shield_sergeant_aura
            if has_dec:
                ap_c = 0
            elif has_sgt:
                ap_c = max(2, ap_c // 2)
                fat_mult *= 0.5

        # 1. Reforged Spear Mastery: 0 AP / 0.5x Fat on first Spear WEAPON piercing attack only (never shield skills!)
        if (
            sk.is_atk
            and sk.is_wep
            and not sk.is_ranged
            and sk.id in ("actives.thrust", "actives.spearwall", "actives.prong", "actives.impale", "actives.rf_sword_thrust", "actives.rf_halberd_impale")
            and "perk.mastery.spear" in a.perks
            and a.main is not None
            and "Spear" in a.main.wep_types
        ):
            max_allow = 0 if a.main.is_2h else 1
            if not a.spear_mastery_spent and tot_moved <= max_allow:
                ap_c = 0
                fat_mult *= 0.5
            elif not a.spear_mastery_spent and ap_c == 0 and tot_moved > max_allow:
                ap_c = 6 if a.main.is_2h else 4

        # 2. Reforged Vigorous Assault: exact `perk_rf_vigorous_assault.nut:isSkillValid` (all melee attacks + Throwing weapons!)
        if sk.is_atk and (not sk.is_ranged or (a.main is not None and a.main.is_throw)) and "perk.rf_vigorous_assault" in a.perks:
            prev_stacks = a.tiles_moved_this_turn // 2
            new_stacks = tot_moved // 2
            drop = new_stacks - prev_stacks if add_tiles > 0 else new_stacks
            if drop > 0 and ap_c > 1:
                ap_c = max(1, ap_c - drop)
                fat_mult *= max(0.0, 1.0 - 0.1 * new_stacks)

        # 3. Reforged Opportunist: 0 AP throw when primed or stepping onto unused enemy corpse
        if sk.is_atk and a.main is not None and a.main.is_throw and "perk.rf_opportunist" in a.perks:
            chk_t = dest_tile if dest_tile >= 0 else a.tile
            corpse_uid = self.corpse_actor[chk_t]
            on_fresh_corpse = corpse_uid >= 0 and self.actors[corpse_uid].side != a.side and self.corpse_used[chk_t] == 0
            if a.opportunist_primed or on_fresh_corpse:
                ap_c = 0
                fat_mult *= 0.5
            elif a.round_le_2_opportunist(self.round):
                ap_c = max(0, ap_c - 2)

        # 4. Reforged Vanquisher
        if sk.is_atk and "perk.rf_vanquisher" in a.perks and not a.vanquisher_spent:
            chk_t = dest_tile if dest_tile >= 0 else a.tile
            if a.vanquisher_active or chk_t in a.vanquisher_tiles:
                if ap_c > 1:
                    ap_c = ap_c // 2

        # 5. Reforged Combo: -1 AP (min 3) on next active skill after non-free skill
        if a.combo_ready and "perk.rf_combo" in a.perks and ap_c > 3:
            ap_c = max(3, ap_c - 1)

        if not is_fixed_fat:
            # 6. Reforged Decisive (2+ stacks: 0.85x active skill Fatigue cost)
            if "perk.rf_decisive" in a.perks and a.decisive_stacks >= 2:
                fat_mult *= 0.85

            # 7. Reforged The Rush of Battle (-5% active skill Fatigue per stack, max 5)
            if "perk.rf_the_rush_of_battle" in a.perks and a.rush_battle_stacks > 0:
                fat_mult *= max(0.75, 1.0 - 0.05 * a.rush_battle_stacks)

            # 8. Reforged Tempo (sword attack Fatigue multiplier from previous turn stacks)
            if "perk.rf_tempo" in a.perks and a.tempo_fat_mult < 0.999 and sk.is_atk and sk.is_wep and a.main is not None and "Sword" in a.main.wep_types:
                fat_mult *= a.tempo_fat_mult

            # 9. Reforged Worn Down (`effects.rf_worn_down`: FatigueEffectMult *= 1.10)
            if a.worn_down_turns > 0 or "effects.rf_worn_down" in a.effects:
                fat_mult *= 1.10

            if fat_c > 0 and abs(fat_mult - 1.0) > 1e-6:
                if sk.base_fat >= 0:
                    raw_f = float(sk.base_fat) * float(sk.base_fat_mult) * fat_mult + float(sk.fat_adj)
                else:
                    raw_f = float(fat_c) * fat_mult
                # Exact Modular Vanilla `skill.getFatigueCost()`: ceil(roundToDec(val, 1))
                fat_c = max(0, int(math.ceil(round(raw_f, 1))))

        return max(0, ap_c), max(0, fat_c)

    def _is_divertable_ranged(self, attacker: ActorState, sk: SkillState, dist: int) -> bool:
        """Exact `MV_getDiversionChance` precondition: ranged, `MaxRangeBonus > 1`, `dist > 1`."""
        if not sk.is_ranged or dist <= 1 or sk.max_r <= 2:
            return False
        if sk.id in (
            "actives.throw_javelin",
            "actives.throw_axe",
            "actives.throw_spear",
            "actives.throw_balls",
            "actives.fire_handgonne",
        ):
            return False
        if attacker.main is not None and attacker.main.is_throw and sk.id != "actives.pale_corpse_shot":
            return False
        return True

    def calc_hitchance(self, attacker: ActorState, target: ActorState, sk: SkillState, from_tile: Optional[int] = None) -> int:
        if not target.alive or target.is_non_combatant:
            return 0
        if not sk.uses_hitchance or sk.id in NON_HITCHANCE_SKILL_IDS:
            return 100
        u_tile = attacker.tile if from_tile is None else from_tile
        t_tile = target.tile
        use_dec_cache = (self._fog_mask_depth > 0 and self._fog_unmask_suspend == 0)
        hc_key = None
        if use_dec_cache:
            hc_key = (
                u_tile, t_tile, attacker.uid, target.uid, sk.id,
                id(attacker.main), id(attacker.off), attacker.dmg_min, attacker.tiles_moved_this_turn,
            )
            cached_hc = self._hc_cache.get(hc_key)
            if cached_hc is not None:
                self.cache_stats["hc_hits"] += 1
                return cached_hc
            self.cache_stats["hc_misses"] += 1
        dist = self._dist_rows_py[u_tile][t_tile]
        lvl_diff = self._levels_py[t_tile] - self._levels_py[u_tile]

        adj_sw = self.adj_sw_allies(target)
        if sk.is_ranged:
            dyn_hb = sk.hit_bonus
            dyn_hpt = sk.hit_per_tile
            if dyn_hb == 0:
                if sk.id in ("actives.aimed_shot", "actives.shoot_stake"):
                    dyn_hb = 10
                elif sk.id == "actives.shoot_bolt":
                    dyn_hb = 15
                elif sk.id == "actives.rf_arrow_to_the_knee":
                    dyn_hb = -10
                elif sk.id in ("actives.throw_javelin", "actives.throw_axe", "actives.throw_balls", "actives.throw_spear"):
                    dyn_hb = 20
            if dyn_hpt == 0:
                if sk.id in ("actives.quick_shot", "actives.rf_arrow_to_the_knee", "actives.rf_flaming_arrows"):
                    dyn_hpt = -4
                elif sk.id == "actives.aimed_shot":
                    dyn_hpt = -2
                elif sk.id in ("actives.shoot_bolt", "actives.shoot_stake"):
                    dyn_hpt = -3
                elif sk.id in ("actives.throw_javelin", "actives.throw_axe", "actives.throw_balls", "actives.throw_spear"):
                    dyn_hpt = -15
            if "special.night" in attacker.effects and sk.id != "actives.pale_weaken":
                dyn_hpt -= 10
            rsk_add = float(dyn_hb + (attacker.main.acc_add if attacker.main is not None else 0))
            # P0 `perk.bp_aug.close_combat_archer`: -10 RSk when firing bow in hostile ZoC
            if "perk.bp_aug.close_combat_archer" in attacker.perks and self.zoc_count_at(u_tile, attacker.side) > 0:
                rsk_add -= 10.0
            # Reforged 0.9.3 `perk_rf_target_practice.nut` L30 live behavior: unconditional +10 RSk on Bow weapon skills
            if "perk.rf_target_practice" in attacker.perks and sk.is_wep and attacker.main is not None and attacker.main.is_bow:
                rsk_add += 10.0
            # Reforged `perk.rf_steady_brace`: +10 RSk on Firearm when stationary
            if "perk.rf_steady_brace" in attacker.perks and attacker.steady_brace_active and attacker.main is not None and attacker.main.is_firearm:
                rsk_add += 10.0
            if attacker.fast_adapt_stacks > 0:
                rsk_add += attacker.fast_adapt_stacks * 10.0
            if target.prey_turns > 0 and ("undead" in attacker.flags or "isChief" in attacker.flags):
                rsk_add += 10.0
            atk_val = attacker.effective_rsk_float() + rsk_add * attacker.ranged_skill_mult()
            def_val = float(target.effective_rdef(adj_sw, 0))
            # Pale Sovereign `effects.pale_living_bond`: living brother adj to permanent undead gets +5 RDef
            if "effects.pale_living_bond" in target.effects and "undead" not in target.flags and target.adj_undead_ally:
                def_val += 5.0
            # Vanilla/Reforged `perk.anticipation`: +max(10, floor(dist * (1 + 0.10 * base_rdef))) vs ranged (scaled by champion def mult)
            if "perk.anticipation" in target.perks and dist > 0:
                def_val += float(int(math.floor(max(10, int(math.floor(dist * (1.0 + 0.10 * max(0, target.base_rdef))))) * target._champion_def_mult())))
            # Reforged `special/double_grip.nut`: double-grip Dagger +floor(Init * 0.1) RDef vs later attackers
            if target.main is not None and "Dagger" in target.main.wep_types and not target.main.is_2h and target.off is None and (target.is_turn_done or target.turn_started):
                dg_b = int(math.floor(max(0.0, target.stat_initiative()) * 0.1))
                if dg_b > 0:
                    def_val += float(dg_b)
            # Reforged `ghost_racial.nut`: +10 MDef/RDef per tile of distance beyond 1
            if ("racial.ghost" in target.effects or "ghost" in target.flags) and dist > 1:
                def_val += float((dist - 1) * 10)
            # Shield bypass (`!sk.shield_rel`) subtracted from target defense BEFORE >50 diminishing returns
            if not sk.shield_rel and target.has_shield:
                _, sh_live_r = target._shield_live_def()
                def_val -= float(sh_live_r)
                if not sk.sw_rel and "effects.shieldwall" in target.effects:
                    def_val -= float(int(math.floor(target.off.rdef * (1.25 if target.spec_shield else 1.0))))
            # Vanilla BB `actor.getDefense` diminishing returns above 50 defense (unfloored `.5` float)
            if def_val > 50.0:
                def_val = 50.0 + (def_val - 50.0) * 0.5
            to_hit = atk_val - def_val
            to_hit += max(0, dist - sk.min_r) * dyn_hpt
        else:
            dyn_hb = sk.hit_bonus
            dyn_hpt = sk.hit_per_tile
            if sk.id == "actives.disarm":
                # Vanilla/Reforged `disarm_skill.nut` applies -20 (-10 with Cleaver Mastery) in `onAnySkillUsed`
                dyn_hb = -10 if "perk.mastery.cleaver" in attacker.perks else -20
            elif dyn_hb == 0:
                if sk.id in ("actives.thrust", "actives.impale", "actives.prong"):
                    dyn_hb = 10
                elif sk.id in ("actives.slash", "actives.strike", "actives.overhead_strike", "actives.gash"):
                    dyn_hb = 5
                elif sk.id == "actives.puncture":
                    dyn_hb = -15
                elif sk.id == "actives.rf_lash_pole":
                    dyn_hb = -10
                elif sk.id == "actives.shatter":
                    dyn_hb = -5
                elif sk.id in ("actives.reap", "actives.rf_cleaving_swing"):
                    dyn_hb = -10
                elif sk.id in ("actives.thresh", "actives.round_swing"):
                    dyn_hb = -15
                elif sk.id in ("actives.knock_back", "actives.rf_shield_bash"):
                    dyn_hb = 25
                elif sk.id in ("actives.hook", "actives.repel"):
                    dyn_hb = 10
                elif sk.id == "actives.lunge" and attacker.side != 0:
                    dyn_hb = -20
            # Sword Mastery +5% on Swing / Split (Reforged `gash_skill.nut` already grants unconditional +5% without mastery)
            if "perk.mastery.sword" in attacker.perks and sk.id in ("actives.swing", "actives.split"):
                dyn_hb += 5
            # Reforged `perk.rf_death_dealer`: +10 MSk on melee AoE attacks
            if "perk.rf_death_dealer" in attacker.perks and sk.is_atk and sk.is_aoe and not sk.is_ranged:
                dyn_hb += 10
            # Reforged `perk.rf_line_breaker`: +15 MSk on knock_back
            if "perk.rf_line_breaker" in attacker.perks and sk.id == "actives.knock_back":
                dyn_hb += 15
            # Reforged 2-tile weapon close-quarters malus (-15 MSk at dist==1 when unmastered)
            if dist == 1 and sk.max_r >= 2:
                if sk.id in ("actives.rf_flail_pole", "actives.rf_lash_pole") and "perk.mastery.flail" not in attacker.perks:
                    dyn_hb -= 15
                elif sk.id == "actives.rf_voulge_cleave" and "perk.mastery.cleaver" not in attacker.perks:
                    dyn_hb -= 15
                elif sk.id in ("actives.impale", "actives.strike", "actives.rupture", "actives.reap", "actives.rf_gouge") and "perk.mastery.polearm" not in attacker.perks:
                    dyn_hb -= 15
            msk_add = float(dyn_hb + (attacker.main.acc_add if attacker.main is not None else 0))
            if attacker.pale.phase_turns > 0:
                msk_add += 10.0
            # Pale Sovereign `effects.pale_living_bond`: permanent undead adj to Confident living gets +5 MSk
            if "effects.pale_living_bond" in attacker.effects and "undead" in attacker.flags and attacker.adj_confident_living:
                msk_add += 5.0
            # Reforged `perk.rf_pattern_recognition`: per-opponent MSk bonus
            if "perk.rf_pattern_recognition" in attacker.perks:
                pr_s = attacker.pattern_recog.get(target.uid, 0)
                if pr_s > 0:
                    msk_add += float(min(15, pr_s * 3) + max(0, pr_s - 5))
            # Reforged `perk.rf_exploit_opening`: +max(10, live shield MDef) against Opponent
            if "perk.rf_exploit_opening" in attacker.perks and target.uid in attacker.exploit_opponents:
                sh_def_b = target._shield_live_def()[0] if (sk.shield_rel and target.has_shield) else 0
                msk_add += float(max(10, sh_def_b))
            if attacker.fast_adapt_stacks > 0:
                msk_add += attacker.fast_adapt_stacks * 10.0
            if target.prey_turns > 0 and ("undead" in attacker.flags or "isChief" in attacker.flags):
                msk_add += 10.0

            # Reforged `rf_reach` calculation (exact formula from rf_reach.nut L60-115 + BF/Nimble/Poise/Duelist/FormidableApproach/SweepingStrikes)
            is_ghost_no_reach = ("racial.ghost" in attacker.effects and attacker.reach <= 0) or sk.id in ("actives.ghastly_touch", "actives.pale_ghost_touch")
            if attacker.aff_reach and target.aff_reach and not is_ghost_no_reach and dist <= 2:
                reach_los = True
                if dist == 2:
                    for d in range(6):
                        nb = self.neighbors[u_tile, d]
                        if nb >= 0 and self.tile_dist(nb, t_tile) == 1 and (self.occ_actor[nb] >= 0 or self.static_blocked[nb] != 0):
                            reach_los = False
                            break
                if reach_los:
                    a_reach = attacker.effective_reach(for_defense=False, sk_id=sk.id)
                    t_reach = target.effective_reach(for_defense=True)
                    if "perk.rf_sweeping_strikes" in target.perks and target.sweeping_strikes_active and attacker.uid in target.sweeping_strikes_targets:
                        t_reach += 3
                    diff = a_reach - t_reach
                    if diff > 0:
                        diff = max(0, diff - target.def_ri)
                    elif diff < 0:
                        if target.uid in attacker.hit_enemies_reach:
                            diff = 0
                        eff_off_ri = attacker.off_ri
                        if (
                            "perk.mastery.dagger" in attacker.perks
                            and attacker.main is not None
                            and "Dagger" in attacker.main.wep_types
                            and not target.turn_started
                            and not target.is_turn_done
                        ):
                            eff_off_ri += 999
                        if "perk.duelist" in attacker.perks and attacker.has_shield:
                            eff_off_ri += attacker.def_ri
                        if "perk.battle_forged" in attacker.perks:
                            eff_off_ri += min(2, (attacker.head_armor + attacker.body_armor) // 300)
                        if ("perk.nimble" in attacker.perks and (attacker.nimble_hp_mult < 0.999 or attacker.nimble_arm_mult < 0.999)) and target.stat_initiative() < attacker.stat_initiative():
                            eff_off_ri += 1
                        if ("perk.rf_poise" in attacker.perks and (attacker.poise_hp_mult < 0.999 or attacker.poise_arm_mult < 0.999)) and target.stat_initiative() < attacker.stat_initiative():
                            eff_off_ri += 1
                        diff = min(0, diff + eff_off_ri)
                    if diff != 0:
                        abs_d = abs(diff)
                        bonus = 0
                        for i in range(abs_d):
                            bonus += max(1, 5 - i)
                        # Reforged `perk.rf_formidable_approach`: +1 BonusPerReachAdvantage when adjacent with ZoC & not unregistered by melee hit
                        a_bra = attacker.bonus_ra + (1 if (attacker.bonus_ra == 0 and dist == 1 and "perk.rf_formidable_approach" in attacker.perks and attacker.has_zoc() and target.uid not in attacker.formidable_unregistered) else 0)
                        t_bra = target.bonus_ra + (1 if (target.bonus_ra == 0 and dist == 1 and "perk.rf_formidable_approach" in target.perks and target.has_zoc() and attacker.uid not in target.formidable_unregistered) else 0)
                        if diff > 0:
                            msk_add += float(bonus + diff * a_bra)
                        else:
                            msk_add += float(-bonus + diff * t_bra)

            # Reforged `special.rf_polearm_adjacency`: -10 MSk per adjacent lower-reach enemy (ONLY on actors carrying `special.rf_polearm_adjacency`)
            if "special.rf_polearm_adjacency" in attacker.effects and sk.max_r > 1 and sk.is_wep and sk.id != "actives.whip":
                my_r = attacker.effective_reach(for_defense=False, sk_id=sk.id)
                adj_low = 0
                for d_nb in range(6):
                    nb = self.neighbors[u_tile, d_nb]
                    if nb >= 0 and self.occ_actor[nb] >= 0 and abs(int(self.levels[nb]) - int(self.levels[u_tile])) <= 1:
                        foe = self.actors[self.occ_actor[nb]]
                        if foe.alive and foe.side != attacker.side and foe.effective_reach(for_defense=True) < my_r:
                            adj_low += 1
                if adj_low > 0:
                    msk_add -= 10.0 * adj_low

            atk_val = attacker.effective_msk_float() + msk_add * attacker.melee_skill_mult()

            def_val = float(target.effective_mdef(adj_sw, 0, 0)) + 2 * self._pale_soul_fear_count(target)
            # Reforged `perk.rf_pattern_recognition`: per-opponent MDef bonus
            if "perk.rf_pattern_recognition" in target.perks:
                pr_d = target.pattern_recog.get(attacker.uid, 0)
                if pr_d > 0:
                    def_val += float(min(15, pr_d * 3) + max(0, pr_d - 5))
            # Reforged `special/double_grip.nut`: double-grip Dagger +floor(Init * 0.1) MDef vs later attackers
            if target.main is not None and "Dagger" in target.main.wep_types and not target.main.is_2h and target.off is None and (target.is_turn_done or target.turn_started):
                dg_b = int(math.floor(max(0.0, target.stat_initiative()) * 0.1))
                if dg_b > 0:
                    def_val += float(dg_b)
            # Reforged `ghost_racial.nut`: +10 MDef/RDef per tile of distance beyond 1
            if ("racial.ghost" in target.effects or "ghost" in target.flags) and dist > 1:
                def_val += float((dist - 1) * 10)
            # Flail / Lash shield bypass (`!sk.shield_rel`): subtract live decayed shield bonus BEFORE >50 diminishing returns!
            if not sk.shield_rel and target.has_shield:
                sh_live_m, _ = target._shield_live_def()
                def_val -= float(sh_live_m)
                if not sk.sw_rel and "effects.shieldwall" in target.effects:
                    def_val -= float(int(math.floor(target.off.mdef * (1.25 if target.spec_shield else 1.0))))
            # Vanilla BB `actor.getDefense` diminishing returns above 50 defense (applied BEFORE surround bonus, unfloored `.5` float!)
            if def_val > 50.0:
                def_val = 50.0 + (def_val - 50.0) * 0.5
            # Surround bonus (Reforged actor.getSurroundedBonus + `perk.backstabber` onAnySkillUsed + `perk.rf_phalanx` StartSurroundCountAt!)
            surr_cnt = self.surrounded_count(target, attacker, u_tile)
            if "perk.rf_phalanx" in target.perks and target.adj_phalanx_allies > 0:
                surr_cnt = max(0, surr_cnt - target.adj_phalanx_allies)
            if surr_cnt > 0:
                eff_sb = attacker.surr_bonus + (5.0 if ("perk.backstabber" in attacker.perks and attacker.surr_bonus < 9.5) else 0.0)
                sb = surr_cnt * eff_sb - surr_cnt * target.surr_def
                if "perk.underdog" in target.perks:
                    sb = min(0.0, sb)
                to_hit = (atk_val - def_val) + sb
            else:
                to_hit = atk_val - def_val
            if dyn_hpt != 0:
                to_hit += max(0, dist - sk.min_r) * dyn_hpt

        # Elevation (+10 uphill advantage, -10 per level uphill disadvantage)
        if lvl_diff < 0:
            to_hit += 10.0
        elif lvl_diff > 0:
            to_hit -= 10.0 * lvl_diff

        # Ranged cover penalty (`MV_getDiversionChance`: 0.75 * mult; Bullseye = 2/3 -> 0.50; `rf_take_aim` zeroes cover on Crossbows!)
        if self._is_divertable_ranged(attacker, sk, dist):
            has_take_aim = "effects.rf_take_aim" in attacker.effects and attacker.main is not None and attacker.main.is_xbow
            if not has_take_aim:
                blocked = has_ranged_cover_blocker(
                    u_tile, t_tile, attacker.uid, target.uid,
                    self.dist_mat, self.pos_x, self.pos_y, self.levels, self.occ_actor, self.blocks_los, self.grid_lookup
                )
                if blocked:
                    blk_mult = (2.0 / 3.0) if "perk.bullseye" in attacker.perks else 1.0
                    if dist == 2 and "perk.rf_nailed_it" in attacker.perks:
                        blk_mult *= 0.50
                    block_chance = min(0.75, 0.75 * blk_mult)
                    to_hit = math.floor(to_hit * (1.0 - block_chance))

        res_hc = max(5, min(95, int(math.floor(to_hit + 1e-6))))
        if hc_key is not None:
            self._hc_cache[hc_key] = res_hc
        return res_hc

    def _select_aoo_skill(self, foe: ActorState) -> Optional[SkillState]:
        """Select valid 1-tile Attack of Opportunity skill, preferring weapon skills over `wolf_bite` per Reforged `isIgnoredAsAOO`."""
        fallback = None
        has_wep = foe.main is not None and foe.disarm_turns == 0
        for s in foe.skills.values():
            if not s.is_atk or s.is_ranged or s.is_aoe or s.id in UTILITY_ATTACK_IDS or s.min_r > 1 or s.max_r < 1:
                continue
            if has_wep and s.id in ("actives.zombie_bite", "actives.rf_vampire_bite", "actives.hand_to_hand"):
                continue
            if s.is_wep:
                return s
            if fallback is None and s.id != "actives.wolf_bite":
                fallback = s
        if fallback is not None:
            return fallback
        wb = foe.skills.get("actives.wolf_bite")
        return wb if (wb is not None and not has_wep) else None

    def _resolve_natural_bite_props(self, attacker: ActorState, sk: SkillState) -> Tuple[int, int, float, int]:
        """Exact Reforged `onAnySkillUsed` weapon-contribution subtraction + bite damage/armor/head-chance addition."""
        b_min = attacker.dmg_min
        b_max = attacker.dmg_max
        b_arm = attacker.dmg_arm_mult
        b_hc = attacker.head_chance
        if attacker.main is not None:
            b_min -= attacker.main.dmg_min
            b_max -= attacker.main.dmg_max
            if attacker.main.arm_mult > 0.05:
                b_arm /= attacker.main.arm_mult
            b_hc -= attacker.main.head_chance
        if sk.id == "actives.wolf_bite":
            d_min, d_max, arm_m, hc_add = max(1, b_min + 20), max(1, b_max + 40), b_arm * 0.40, 0
        elif sk.id == "actives.rf_vampire_bite":
            d_min, d_max, arm_m, hc_add = max(1, b_min + 20), max(1, b_max + 35), b_arm * 0.50, 35
        else:  # actives.rf_zombie_orc_bite
            d_min, d_max, arm_m, hc_add = max(1, b_min + 25), max(1, b_max + 50), b_arm * 0.70, 15
        if d_max < d_min:
            d_max = d_min
        return d_min, d_max, arm_m, min(100, max(0, b_hc) + hc_add)

    def _is_piercing_attack(self, attacker: ActorState, sk: SkillState) -> bool:
        """Return True if attack deals Reforged `Const.Damage.DamageType.Piercing`."""
        if sk.is_ranged:
            if sk.id in ("actives.pale_corpse_shot", "actives.throw_axe", "actives.sling_stone", "actives.fire_handgonne"):
                return False
            if attacker.main is not None and ("Axe" in attacker.main.wep_types or "Throwing" in attacker.main.wep_types and "Axe" in attacker.main.wep_types):
                return False
            return True
        if sk.id in PIERCING_MELEE_SKILL_IDS:
            return True
        if attacker.main is not None and ("Spear" in attacker.main.wep_types or "Dagger" in attacker.main.wep_types):
            if sk.id not in ("actives.split_shield", "actives.knock_back", "actives.repel", "actives.hook"):
                return True
        return False

    def _target_allows_headshot(self, target: ActorState) -> bool:
        if "perk.steel_brow" in target.perks:
            return False
        c_lo = target.cls.lower()
        for sub in NO_HEADSHOT_CLS_SUBSTRS:
            if sub in c_lo:
                return False
        return True

    def _compute_attack_damage_inputs(self, attacker: ActorState, target: ActorState, sk: SkillState) -> Tuple[float, float, float, float, float, float, float, float]:
        """Return `(raw_avg, dmg_mult, reg_mult, arm_mult, dir_frac, recv_tot, p_head, head_mult)`."""
        is_nat_bite = sk.id in ("actives.wolf_bite", "actives.rf_vampire_bite", "actives.rf_zombie_orc_bite")
        nat_arm_mult = attacker.dmg_arm_mult
        nat_hc = attacker.head_chance
        if is_nat_bite:
            nb_min, nb_max, nat_arm_mult, nat_hc = self._resolve_natural_bite_props(attacker, sk)
            raw_avg = (nb_min + nb_max) * 0.5
        elif sk.id == "actives.pale_ghost_touch":
            raw_avg = 20.0
        elif sk.id == "actives.pale_nether_step" and attacker.main is not None:
            raw_avg = (attacker.main.dmg_min + attacker.main.dmg_max) * 0.5
        elif sk.id == "actives.pale_corpse_shot":
            raw_avg = 25.0
        elif sk.id == "actives.rf_ethereal_bite":
            raw_avg = 20.0
        else:
            raw_avg = (attacker.dmg_min + attacker.dmg_max) * 0.5
            if raw_avg <= 1.0 and attacker.main is not None:
                raw_avg = (attacker.main.dmg_min + attacker.main.dmg_max) * 0.5
                if not attacker.main.is_2h and attacker.off is None and not attacker.main.is_ranged:
                    raw_avg *= 1.25
            if raw_avg <= 1.0:
                raw_avg = 30.0
            if sk.cls in ("rf_halberd_sunder_skill", "rf_great_cleave_skill") or sk.id in ("actives.overhead_strike", "actives.smite", "actives.cudgel"):
                raw_avg += 20.0

        dmg_mult = (attacker.ranged_mult if sk.is_ranged else attacker.melee_mult) * attacker.dmg_tot_mult
        dmg_mult *= 1.0 + self._pale_soul_fear_count(attacker) * 0.08
        if not sk.is_ranged and attacker.pale.phase_turns > 0:
            dmg_mult *= 1.15
        if attacker.pale.followers & PALE_FOLLOWER_BANSHEE and self.low_morale(target):
            dmg_mult *= 1.15
        if attacker.pale.numb_turns > 0:
            dmg_mult *= 0.75
        if sk.id == "actives.cascade":
            dmg_mult /= 3.0
        if attacker.has_legatus_aura:
            dmg_mult *= 1.10
        if attacker.for_free_proc_mult < 0.999:
            dmg_mult *= attacker.for_free_proc_mult
        if "effects.pale_dead_command_status" in attacker.effects and attacker.side != target.side:
            dmg_mult *= 1.10
        if "effects.pale_flesh_frenzy" in attacker.effects:
            dmg_mult *= 1.0 + min(6, int(math.floor((1.0 - attacker.hp_pct) * 10.0 + 1e-4))) * 0.05
        if "effects.pale_first_strike" in attacker.effects and attacker.side != target.side and not target.turn_started and not target.is_turn_done:
            dmg_mult *= 1.25
        if sk.id == "actives.knock_out":
            dmg_mult *= 0.50
        dmg_mult *= attacker._injury_stat_mult(4)
        # Reforged `special/double_grip.nut`: Puncture with double-grip Dagger divides out 1.25x bonus
        if sk.id == "actives.puncture" and attacker.main is not None and "Dagger" in attacker.main.wep_types and not attacker.main.is_2h and attacker.off is None:
            dmg_mult /= 1.25
        if "perk.rf_decisive" in attacker.perks and attacker.decisive_stacks >= 3:
            dmg_mult *= 1.15
        if "perk.rf_calculated_strikes" in attacker.perks and not target.turn_started and not target.is_turn_done:
            dmg_mult *= 1.20
        if "perk.rf_double_strike" in attacker.perks and attacker.double_strike_ready and not sk.is_ranged:
            dmg_mult *= 1.20
        if "perk.rf_ghostlike" in attacker.perks and attacker.ghostlike_ready and not sk.is_ranged:
            dmg_mult *= 1.25
        if attacker.has_echo_aura:
            dmg_mult *= 1.08
        if attacker.curse_turns > 0 and not attacker.r1_curse:
            dmg_mult *= 0.80
        if attacker.wither_turns > 0:
            dmg_mult *= 0.75
        if attacker.undead_poison_turns > 0 or "effects.bgp_undead_poison" in attacker.effects:
            dmg_mult *= 0.85
        if attacker.kf_turns > 0:
            dmg_mult *= 1.25
        # Reforged `perk_coup_de_grace.nut`: injuries, stunned, rooted, net, web, sleeping (NOT dazed!)
        if "perk.coup_de_grace" in attacker.perks and (target.injury_count > 0 or target.is_stunned or target.is_rooted or "effects.sleeping" in target.effects or "effects.web" in target.effects):
            dmg_mult *= 1.20
        if "perk.rf_exploit_opening" in attacker.perks and target.uid in attacker.exploit_opponents:
            dmg_mult *= 1.20
        if target.prey_turns > 0 and ("undead" in attacker.flags or "isChief" in attacker.flags):
            dmg_mult *= 1.20
        if target.has_doom_aura and "undead" in attacker.flags:
            dmg_mult *= 1.15
        if attacker.daze_turns > 0:
            dmg_mult *= 0.75
        if attacker.distracted_turns > 0 or "effects.distracted" in attacker.effects:
            dmg_mult *= 0.65
        if "effects.rf_deep_impact" in attacker.effects:
            dmg_mult *= 0.50
        if "perk.rf_death_dealer" in attacker.perks and sk.is_atk and sk.is_aoe and not sk.is_ranged:
            dmg_mult *= 1.10

        reg_mult = 1.0 if sk.id == "actives.pale_ghost_touch" else attacker.dmg_reg_mult
        arm_mult = 1.0 if sk.id == "actives.pale_corpse_shot" else (nat_arm_mult if is_nat_bite else attacker.dmg_arm_mult)
        if sk.cls == "rf_halberd_impale_skill":
            arm_mult = max(0.10, arm_mult - 0.20)
        eff_dir_add = 0.0 if is_nat_bite else (attacker.dir_add + (attacker.dir_ranged_add if sk.is_ranged else attacker.dir_melee_add))
        eff_dir_mult = attacker.dir_mult
        dist_at = self.tile_dist(attacker.tile, target.tile)
        # Reforged `perk_duelist.nut`: 1H melee +0.25 (+0.10 extra with shield), 2H melee +0.15 if weapon AOO base AP <= 4
        if not sk.is_ranged and not is_nat_bite and "perk.duelist" in attacker.perks and attacker.main is not None and attacker.main.is_melee and sk.is_wep and sk.id not in ("actives.puncture", "actives.split_shield"):
            if not attacker.main.is_2h:
                eff_dir_add += 0.35 if attacker.has_shield else 0.25
            elif sk.ap <= 4:
                eff_dir_add += 0.15
        # Reforged `perk_rf_steady_brace.nut`: Crossbow +0.10 direct damage when stationary this turn
        if sk.is_ranged and "perk.rf_steady_brace" in attacker.perks and attacker.steady_brace_active and attacker.main is not None and attacker.main.is_xbow:
            eff_dir_add += 0.10
        # Reforged `perk.rf_through_the_gaps`: Spear piercing +0.175 expected direct damage
        if not sk.is_ranged and "perk.rf_through_the_gaps" in attacker.perks and attacker.main is not None and "Spear" in attacker.main.wep_types and self._is_piercing_attack(attacker, sk):
            eff_dir_add += 0.175
        # Reforged `perk.rf_between_the_ribs`: Dagger piercing *(1 + 0.10*surr) on reg & direct mult
        if not sk.is_ranged and "perk.rf_between_the_ribs" in attacker.perks and attacker.main is not None and "Dagger" in attacker.main.wep_types and self._is_piercing_attack(attacker, sk):
            surr_b = self.surrounded_count(target, attacker, attacker.tile)
            if surr_b > 0:
                btr_m = 1.0 + 0.10 * surr_b
                reg_mult *= btr_m
                eff_dir_mult *= btr_m
        # Reforged `perk.rf_ghostlike`: +0.20 direct dmg
        if not sk.is_ranged and "perk.rf_ghostlike" in attacker.perks and attacker.ghostlike_ready:
            eff_dir_add += 0.20
        # Reforged `perk.bullseye`: unobstructed ranged shot +0.10 (Bow) or +0.20 (other ranged) direct dmg
        if sk.is_ranged and "perk.bullseye" in attacker.perks:
            is_unob = not self._is_divertable_ranged(attacker, sk, dist_at) or (
                "effects.rf_take_aim" in attacker.effects and attacker.main is not None and attacker.main.is_xbow
            ) or not has_ranged_cover_blocker(
                attacker.tile, target.tile, attacker.uid, target.uid,
                self.dist_mat, self.pos_x, self.pos_y, self.levels, self.occ_actor, self.blocks_los, self.grid_lookup
            )
            if is_unob:
                eff_dir_add += 0.10 if (attacker.main is not None and attacker.main.is_bow) else 0.20

        # Exact `special.rf_direct_damage_limiter`: cap non-1.0 direct damage at 0.95 (excess -> % chance for 1.0)
        direct_base = sk.dir_mult
        if sk.id == "actives.pale_nether_step" and attacker.main is not None:
            direct_base = attacker.main.dir_mult
            eff_dir_add += 0.35
        if "perk.pale_ud_soul_rend" in attacker.perks and self.low_morale(target):
            eff_dir_add += 0.15
        if not sk.is_ranged:
            if "effects.pale_cold_pierce" in attacker.effects:
                eff_dir_add += 0.20
            if attacker.pale.followers & PALE_FOLLOWER_BANSHEE:
                eff_dir_add += 0.10
        raw_dir_unclamped = eff_dir_mult * (direct_base + eff_dir_add)
        if sk.dir_mult < 1.0 and raw_dir_unclamped > 0.95:
            exc_p = min(0.95, raw_dir_unclamped - 0.95)
            dir_frac = 0.95 + exc_p * 0.05
        else:
            dir_frac = min(1.0, raw_dir_unclamped)
        if sk.id in ("actives.puncture", "actives.ghastly_touch", "actives.rf_ethereal_bite", "actives.pale_ghost_touch"):
            dir_frac = 1.0
            arm_mult = 0.0
        elif sk.id in ("actives.crush_armor", "actives.destroy_armor", "actives.demolish_armor"):
            arm_mult *= 2.0
        elif sk.id in ("actives.decapitate", "actives.exesword_decapitate"):
            reg_mult *= 1.0 + (1.0 - target.hp_pct)
        elif sk.id == "actives.split_man":
            dmg_mult *= 1.35

        # Reforged Throwing Mastery (`1.30x` at <= 2 tiles, `1.20x` at 3 tiles, `1.0x` at >= 4 tiles)
        if sk.is_ranged and attacker.main is not None and attacker.main.is_throw and "perk.mastery.throwing" in attacker.perks:
            if dist_at <= 2:
                dmg_mult *= 1.30
            elif dist_at == 3:
                dmg_mult *= 1.20
        if sk.id == "actives.aimed_shot":
            reg_mult *= 1.10

        recv_tot = target.recv_tot * (target.recv_ranged if sk.is_ranged else target.recv_melee)
        if target.has_legatus_aura:
            recv_tot *= 0.90
        if "effects.pale_grave_blade_status" in target.effects:
            recv_tot *= 1.10
        if "effects.indomitable" in target.effects:
            recv_tot *= 0.50

        eff_head_c = 0 if sk.id == "actives.rf_arrow_to_the_knee" else (
            nat_hc if is_nat_bite else (
                attacker.head_chance + (
                    25 if (sk.is_ranged and "perk.rf_iron_sights" in attacker.perks and attacker.main is not None and (attacker.main.is_xbow or attacker.main.is_firearm)) else 0
                ) + (
                    20 if (not sk.is_ranged and dist_at == 2 and "perk.rf_leverage" in attacker.perks) else 0
                ) + (
                    15 if (not sk.is_ranged and "perk.rf_bear_down" in attacker.perks and attacker.main is not None and "Mace" in attacker.main.wep_types and (target.is_stunned or target.daze_turns > 0 or target.stagger_turns > 0 or target.is_rooted or target.rattled_turns > 0)) else 0
                )
            )
        )
        if attacker.head_hunter_ready and "perk.head_hunter" in attacker.perks and not is_nat_bite:
            p_head = 1.0
        elif sk.id in ("actives.lash", "actives.rf_lash_pole"):
            p_head = 1.0
        else:
            p_head = min(0.95, max(0.0, eff_head_c / 100.0))
        h_m_base = attacker.head_mult
        if (
            not sk.is_ranged
            and attacker.main is not None
            and "Axe" in attacker.main.wep_types
            and sk.id in ("actives.chop", "actives.split_man", "actives.round_swing")
        ):
            h_m_base = max(h_m_base, 2.0)
        h_mult = h_m_base if self._target_allows_headshot(target) else 1.0
        return raw_avg, dmg_mult, reg_mult, arm_mult, dir_frac, recv_tot, p_head, h_mult

    def _on_before_dmg_received_mults(self, target: ActorState, attacker: ActorState, sk: SkillState, part: int, cur_arm: float, consume_soften: bool = False) -> Tuple[float, float, float, float]:
        """Exact Reforged 0.9.3 + Pale Sovereign `onBeforeDamageReceived` multipliers: `(tot_m, reg_m, arm_m, dir_m)`."""
        tot_m = 1.0
        reg_m = 1.0
        arm_m = 1.0
        dir_m = 1.0
        using_hc = sk.id not in NON_HITCHANCE_SKILL_IDS

        # 1. Reforged `perk.battle_forged`: 1.0 - 0.0005 * (body + head) on armor damage (no 0.38 clamp!)
        if "perk.battle_forged" in target.perks:
            tot_arm = target.body_armor + target.head_armor
            arm_m *= max(0.0, 1.0 - 0.0005 * tot_arm)

        # 2. Reforged `perk.nimble` (0.50 HP / 0.75 Arm base) & `perk.rf_poise` (0.70 HP / 0.80 Arm base)
        if using_hc:
            if "perk.nimble" in target.perks:
                reg_m *= target.nimble_hp_mult
                arm_m *= target.nimble_arm_mult
            if "perk.rf_poise" in target.perks:
                reg_m *= target.poise_hp_mult
                arm_m *= target.poise_arm_mult

        # 3. Reforged `skeleton_racial.nut`: ONLY reduces `DamageReceivedRegularMult` (0.33 ranged / 0.50 melee piercing)! Armor UNTOUCHED!
        if ("skeleton" in target.flags or "racial.skeleton" in target.effects) and self._is_piercing_attack(attacker, sk):
            reg_m *= 0.33 if sk.is_ranged else 0.50

        # 4. P0 `perk.pale_ud_soften_blows` / `quirk.soften_blows`: first hit per turn -> 0.75x Total Damage
        if (
            ("perk.pale_ud_soften_blows" in target.perks or "quirk.soften_blows" in target.effects)
            and not target.soften_blows_used
            and not target.is_stunned
            and target.morale != MORALE_FLEEING
            and attacker.uid != target.uid
        ):
            tot_m *= 0.75
            if consume_soften:
                target.soften_blows_used = True

        # 4b. P0 `effects.pale_unyielding`: HP < 50% -> 0.85x Total Damage
        if "effects.pale_unyielding" in target.effects and target.hp_pct < 0.5:
            tot_m *= 0.85

        # 5. Reforged `perk.rf_man_of_steel`: direct damage reduced by `min(100, floor(cur_arm * 0.1))%`
        if using_hc and "perk.rf_man_of_steel" in target.perks and cur_arm > 0:
            mos_b = min(100, int(math.floor(cur_arm * 0.1)))
            dir_m *= max(0.0, 1.0 - mos_b * 0.01)

        # 6. Reforged `effects.rf_dismantled`: +20% direct damage per stack on hit body part
        dism_s = target.dismantled_head if part == 1 else target.dismantled_body
        if dism_s > 0:
            dir_m *= 1.0 + 0.20 * dism_s

        # 7. Reforged `perk.rf_soul_link`: 0.60x regular HP damage
        if "perk.rf_soul_link" in target.perks and any(
            o.alive and o.side == target.side and o.uid != target.uid and "perk.rf_soul_link" in o.perks
            for o in self.actors
        ):
            reg_m *= 0.60

        return tot_m, reg_m, arm_m, dir_m

    def calc_hit_damage_received(
        self,
        target: ActorState,
        attacker: ActorState,
        sk: SkillState,
        part: int,
        dmg_reg: float,
        dmg_arm: float,
        dir_frac: float,
        head_mult: float = 1.5,
        consume_soften: bool = False,
        apply_before_recv: bool = True,
        extra_recv_tot: float = 1.0,
    ) -> Tuple[int, int]:
        """Exact `MV_calcArmorDamageReceived` + `MV_calcHitpointsDamageReceived` (returns `(hp_dmg, arm_dmg)`)."""
        cur_arm = float(target.head_armor if part == 1 else target.body_armor)
        if apply_before_recv:
            ob_tot, ob_reg, ob_arm, ob_dir = self._on_before_dmg_received_mults(target, attacker, sk, part, cur_arm, consume_soften=consume_soften)
        else:
            ob_tot, ob_reg, ob_arm, ob_dir = 1.0, 1.0, 1.0, 1.0

        recv_tot = target.recv_tot * (target.recv_ranged if sk.is_ranged else target.recv_melee) * extra_recv_tot * ob_tot
        if target.has_legatus_aura:
            recv_tot *= 0.90
        if "effects.indomitable" in target.effects:
            recv_tot *= 0.50

        a_in = dmg_arm * target.recv_arm * ob_arm * recv_tot
        if dir_frac < 1.0:
            a_hit = min(cur_arm, max(0.0, a_in))
            rem_a = cur_arm - a_hit
            arm_loss = min(int(cur_arm), int(math.ceil(a_hit))) if a_hit > 0.0 else 0
        else:
            a_hit = 0.0
            rem_a = 0.0
            arm_loss = 0

        r_in = dmg_reg * target.recv_reg * ob_reg * recv_tot
        eff_dir = dir_frac * ob_dir
        dmg = max(0.0, r_in * eff_dir - rem_a * 0.10)
        if rem_a <= 0.0 or dir_frac >= 1.0:
            dmg += max(0.0, r_in * max(0.0, 1.0 - eff_dir) - a_hit)
        h_m_eff = head_mult
        if (
            part == 1
            and not sk.is_ranged
            and attacker.main is not None
            and "Axe" in attacker.main.wep_types
            and sk.id in ("actives.chop", "actives.split_man", "actives.round_swing")
        ):
            h_m_eff = max(h_m_eff, 2.0)
        h_m = (h_m_eff if self._target_allows_headshot(target) else 1.0) if part == 1 else 1.0
        dmg *= h_m
        # Exact `MV_calcHitpointsDamageReceived` L161 DamageMinimum floor (`hammer`/`rf_deep_impact`/`batter`/`crush_armor`/`demolish_armor`)
        dmg_min_sk = 0.0
        if sk.id in ("actives.hammer", "actives.rf_deep_impact", "actives.batter", "actives.crush_armor", "actives.destroy_armor", "actives.demolish_armor"):
            dmg_min_sk = 10.0
        if dmg_min_sk > 0.0:
            min_floor = min(round(dmg_min_sk), round(dmg_min_sk * recv_tot))
            return max(0, max(int(math.floor(dmg + 0.5)), int(min_floor))), arm_loss
        return max(0, int(math.floor(dmg + 0.5))), arm_loss

    def expected_damage_preview(self, attacker: ActorState, target: ActorState, sk: SkillState) -> Tuple[float, float]:
        """Exact Vanilla/MV `skill.getExpectedDamage(target)` preview formula (returns `(hp_plus_dir, armor_dmg)`)."""
        if target.is_non_combatant or sk.id in ZERO_WEAPON_DMG_ATTACK_IDS:
            return 0.0, 0.0
        if sk.id == "actives.pale_weaken":
            return 16.0, 0.0
        if target.pale.ward > 0 and sk.id != "actives.cascade":
            return 0.0, 0.0
        raw_avg, dmg_mult, reg_mult, arm_mult, dir_frac, recv_tot, p_head, h_mult = self._compute_attack_damage_inputs(attacker, target, sk)
        # Exact Vanilla `skill.getExpectedDamage`: Melee/RangedDamageMult & target recvTot scale AFTER min(armor) & floor!
        mr_m = attacker.ranged_mult if sk.is_ranged else attacker.melee_mult
        if attacker.curse_turns > 0 and not attacker.r1_curse and not sk.is_ranged:
            # `effects.bgp_curse_of_ages` scales MeleeDamageMult (post-clamp), already inside dmg_mult -> move to post_mult
            mr_m *= 0.80
        pre_tot = dmg_mult / mr_m if mr_m > 1e-6 else dmg_mult
        post_mult = mr_m * recv_tot
        # Vanilla `skill.getExpectedDamage` uses attacker's headshot multiplier (does not query defender steel_brow)
        h_m_prev = attacker.head_mult
        if not sk.is_ranged and attacker.main is not None and "Axe" in attacker.main.wep_types and sk.id in ("actives.chop", "actives.split_man", "actives.round_swing"):
            h_m_prev = max(h_m_prev, 2.0)
        head_w = (1.0 - p_head) + p_head * h_m_prev
        r_pre = raw_avg * reg_mult * pre_tot * head_w
        a_pre = raw_avg * arm_mult * pre_tot * target.recv_arm
        if dir_frac < 1.0:
            armor_blend = float(int(math.floor((1.0 - p_head) * float(target.body_armor) + p_head * float(target.head_armor))))
            a_hit_pre = min(armor_blend, float(int(math.floor(max(0.0, a_pre)))))
            rem_arm = max(0.0, armor_blend - a_hit_pre)
            dir_pre = float(int(math.floor(max(0.0, r_pre * dir_frac - rem_arm * 0.10))))
            hp_pre = float(int(math.floor(max(0.0, r_pre * target.recv_reg - a_hit_pre - dir_pre))))
        else:
            a_hit_pre = 0.0
            dir_pre = float(int(math.floor(max(0.0, r_pre * target.recv_reg))))
            hp_pre = 0.0
        hp_out = hp_pre * post_mult
        dir_out = dir_pre * post_mult
        arm_out = a_hit_pre * post_mult
        if sk.id in ("actives.hammer", "actives.rf_deep_impact", "actives.batter", "actives.crush_armor", "actives.destroy_armor", "actives.demolish_armor"):
            hp_out = max(10.0, hp_out)
        return dir_out + hp_out, arm_out

    def expected_damage_against(self, attacker: ActorState, target: ActorState, sk: SkillState) -> Tuple[float, float]:
        """Return `(expected_hp_dmg, expected_armor_dmg)` conditional on a hit (full Reforged + Pale `onDamageReceived`)."""
        if target.is_non_combatant or sk.id in ZERO_WEAPON_DMG_ATTACK_IDS:
            return 0.0, 0.0
        if sk.id == "actives.pale_weaken":
            return 16.0, 0.0
        if target.pale.ward > 0 and sk.id != "actives.cascade":
            return 0.0, 0.0
        use_dec_cache = (self._fog_mask_depth > 0 and self._fog_unmask_suspend == 0)
        ed_key = None
        if use_dec_cache:
            ed_key = (
                attacker.tile, target.tile, attacker.uid, target.uid, sk.id,
                id(attacker.main), id(attacker.off), attacker.dmg_min,
            )
            cached_ed = self._ed_cache.get(ed_key)
            if cached_ed is not None:
                self.cache_stats["ed_hits"] += 1
                return cached_ed
            self.cache_stats["ed_misses"] += 1
        raw_avg, dmg_mult, reg_mult, arm_mult, dir_frac, recv_tot, p_head, h_mult = self._compute_attack_damage_inputs(attacker, target, sk)
        reg_dmg = raw_avg * reg_mult * dmg_mult
        arm_dmg = raw_avg * arm_mult * dmg_mult

        exp_hp = 0.0
        exp_arm = 0.0
        for part, part_w, cur_arm, pm in (
            (0, 1.0 - p_head, float(target.body_armor), 1.0),
            (1, p_head, float(target.head_armor), h_mult),
        ):
            if part_w <= 0.0:
                continue
            ob_tot, ob_reg, ob_arm, ob_dir = self._on_before_dmg_received_mults(target, attacker, sk, part, cur_arm, consume_soften=False)
            eff_recv_tot = recv_tot * ob_tot
            a_in = arm_dmg * target.recv_arm * ob_arm * eff_recv_tot
            if dir_frac < 1.0:
                a_hit = min(cur_arm, max(0.0, a_in))
                rem_a = cur_arm - a_hit
            else:
                a_hit = 0.0
                rem_a = 0.0
            r_in = reg_dmg * target.recv_reg * ob_reg * eff_recv_tot
            eff_dir = dir_frac * ob_dir
            hp_d = max(0.0, r_in * eff_dir - rem_a * 0.10)
            if rem_a <= 0.0 or dir_frac >= 1.0:
                hp_d += max(0.0, r_in * max(0.0, 1.0 - eff_dir) - a_hit)
            hp_d *= pm
            if sk.id in ("actives.crush_armor", "actives.destroy_armor", "actives.demolish_armor"):
                hp_d = min(10.0, hp_d)
            elif sk.id == "actives.smite" or (not sk.is_ranged and attacker.main is not None and "Hammer" in attacker.main.wep_types and attacker.main.is_2h):
                hp_d = max(10.0, hp_d)
            exp_hp += part_w * hp_d
            exp_arm += part_w * a_hit
        res_ed = (exp_hp, exp_arm)
        if ed_key is not None:
            self._ed_cache[ed_key] = res_ed
        return res_ed

    def check_morale(self, actor: ActorState, change: int, difficulty: float) -> bool:
        if not actor.alive or "undead" in actor.flags or actor.morale == MORALE_IGNORE:
            return False
        if change < 0 and actor.hold_steady_turns > 0:
            return False
        brav = actor.effective_bravery()
        adj_allies = 0
        adj_foes = 0
        adj_threat = 0.0
        for d in range(6):
            nb = self.neighbors[actor.tile, d]
            if nb >= 0 and self.occ_actor[nb] >= 0:
                oa = self.actors[self.occ_actor[nb]]
                if oa.alive and oa.morale != MORALE_FLEEING:
                    if oa.side == actor.side:
                        adj_allies += 1
                    else:
                        adj_foes += 1
                        if "perk.rf_menacing" in oa.perks:
                            adj_threat += 10.0
        min_mor = MORALE_BREAKING if "effects.pale_bound_soul" in actor.effects else MORALE_FLEEING
        if change < 0:
            chance = max(5, min(95, int(round(brav + difficulty + adj_allies * 3.0 - adj_foes * 3.0 - adj_threat))))
            if self.rng.randint(1, 100) > chance and actor.morale > min_mor:
                prev = actor.morale
                actor.morale = max(min_mor, actor.morale - 1)
                if prev == MORALE_CONFIDENT:
                    self.mark_aura_dirty()
                if actor.morale == MORALE_FLEEING and prev != MORALE_FLEEING:
                    self.update_zoc_flag(actor)
                    self._on_actor_fleeing(actor)
                return True
        elif change > 0:
            chance = max(5, min(95, int(round(brav + difficulty - adj_foes * 3.0 - adj_threat))))
            if self.rng.randint(1, 100) <= chance and actor.morale < actor.max_morale and actor.morale > MORALE_FLEEING:
                actor.morale += 1
                if actor.morale == MORALE_CONFIDENT:
                    self.mark_aura_dirty()
                return True
        return False

    def _on_actor_fleeing(self, fleeing_actor: ActorState):
        alive_allies = sum(1 for a in self.actors if a.alive and a.side == fleeing_actor.side and a.morale != MORALE_FLEEING)
        for a in self.actors:
            if not a.alive or a.uid == fleeing_actor.uid or not a.aff_fleeing or "undead" in a.flags:
                continue
            if a.side == fleeing_actor.side and a.morale > MORALE_FLEEING:
                xp_ratio = fleeing_actor.xp / max(1.0, float(a.xp))
                dist = self.tile_dist(fleeing_actor.tile, a.tile)
                diff = 20.0 - fleeing_actor.xp * 0.06 * xp_ratio + (dist ** 1.4) + max(0, alive_allies - 1) * 1.5
                self.check_morale(a, -1, diff)

    def _on_actor_killed(self, killer: Optional[ActorState], victim: ActorState, decapitated: bool = False, sk: Optional[SkillState] = None, is_fatality: bool = False):
        t = victim.tile
        if killer is not None and killer.side != victim.side and killer.alive:
            if killer.pale.followers & PALE_FOLLOWER_BLOOD:
                killer.hp = min(killer.hp_max, killer.hp + 10)
                killer.fat = max(0, killer.fat - 8)
            if killer.pale.followers & PALE_FOLLOWER_BLOOD_FEAST:
                killer.pale.followers &= ~PALE_FOLLOWER_BLOOD_FEAST
                killer.hp = min(killer.hp_max, killer.hp + 20)
                killer.fat = max(0, killer.fat - 10)
            self._spread_ghost_grief(killer)
        rem_death_arm = max(0, victim.body_armor) + max(0, victim.head_armor)
        victim.alive = False
        if 0 <= t < self.n_tiles and self.occ_actor[t] == victim.uid:
            self.occ_actor[t] = -1

        chief = next((a for a in self.actors if a.alive and "isChief" in a.flags and a.side == victim.side), None)
        if victim.is_lich and chief is not None and "perk.bgp_necro_undying_champion" in chief.perks and 0 <= t < self.n_tiles:
            if self.has_usable_corpse(t, allow_guard=True):
                self.queued_shots[t] = self.queued_shots.get(t, 0) + (1 if self.corpse_actor[t] == -2 else 0)
            self.corpse_actor[t] = victim.uid
            self.corpse_used[t] = 0
            self.corpse_max_hp[t] = victim.hp_max
            self.corpse_armor[t] = rem_death_arm
            self.corpse_is_guard[t] = 1
            self.pending_guard_revive_tile = t
            self.pending_guard_death_round = self.round
            self._sync_corpse_index_tile(t)
        elif (not decapitated or victim.cls == "rf_zombie_hero") and "ghost" not in victim.flags and "PaleRaised" not in victim.flags and not victim.is_summon and not victim.is_pet and 0 <= t < self.n_tiles:
            if self.corpse_actor[t] == -2 and self.corpse_used[t] == 0:
                self.queued_shots[t] = self.queued_shots.get(t, 0) + 1
            self.corpse_actor[t] = victim.uid
            self.corpse_used[t] = 0
            self.corpse_max_hp[t] = victim.hp_max
            self.corpse_armor[t] = rem_death_arm
            self.corpse_is_guard[t] = 0
            self._sync_corpse_index_tile(t)
            # Vanilla + Reforged Wiedergänger / Zombie Knight / RF Zombie Hero delayed self-resurrection (1-2 rounds)
            if not victim.has_self_resurrected and "zombie" in victim.cls.lower():
                res_pct = 90 if victim.cls == "rf_zombie_hero" else (60 if victim.cls == "zombie_knight" else 66)
                can_res_decap = (victim.cls == "rf_zombie_hero") or (not decapitated)
                if can_res_decap and self.rng.randint(1, 100) <= res_pct:
                    due_r = self.round + self.rng.randint(1, 2)
                    self.pending_self_res.append((due_r, t, victim.uid, victim.cls, victim.side, victim.faction, decapitated))

        # If Chief died, clear pending Eternal Guard revive
        if "isChief" in victim.flags:
            self.pending_guard_revive_tile = -1

        self.update_zoc_flag(victim)
        self.mark_pos_dirty()
        self.refresh_auras()

        # Reforged RF_Squire mechanic: killing Squire buffs living enemy Knights!
        if victim.cls == "rf_squire":
            for e in self.actors:
                if e.alive and e.side == victim.side and e.cls in ("knight", "rf_knight_anointed"):
                    e.morale = min(e.max_morale, MORALE_CONFIDENT)
                    e.msk += 8
                    e.mdef += 5
                    if e.morale == MORALE_CONFIDENT:
                        self.mark_aura_dirty()

        # Killer perks: Berserk (+4 AP once/turn), Killing Frenzy (2 turns), Vanquisher tile, Aura 2 kill heal
        if killer is not None and killer.alive:
            u_stat = self.stats["unit_dmg"].setdefault(killer.uid, [0, 0, 0])
            u_stat[2] += 1
            if "perk.berserk" in killer.perks and not killer.berserk_spent_this_turn:
                killer.berserk_spent_this_turn = True
                killer.ap = min(killer.dynamic_ap_max(), killer.ap + 4)
            # Reforged `perk.battle_flow`: recovers 10% of base max stamina on first kill per turn
            if "perk.battle_flow" in killer.perks and not killer.battle_flow_used and killer.uses_fatigue():
                killer.battle_flow_used = True
                killer.fat = max(0, killer.fat - int(math.floor(killer.base_stamina * 0.10)))
            # P0 `perk.pale_ud_soul_siphon`: heal up to 20 HP and recover up to 20 Fatigue on kill
            if "perk.pale_ud_soul_siphon" in killer.perks and killer.side != victim.side:
                killer.hp = min(killer.hp_max, killer.hp + 20)
                if killer.uses_fatigue():
                    killer.fat = max(0, killer.fat - 20)
            if killer.cls == "orc_berserker":
                killer.effects.add("effects.berserker_rage")
                killer.dmg_tot_mult = min(1.60, killer.dmg_tot_mult + 0.10)
                killer.recv_tot = max(0.55, killer.recv_tot * 0.92)
            if "perk.killing_frenzy" in killer.perks:
                killer.kf_turns = 2
            # Reforged `perk.rf_sanguinary` (cleaver cutting fatality refunds +3 AP, max 2/turn, once per attack)
            # and `perk.rf_bloodlust` (cleaver fatality adds +2 stacks, max 2: +15%/stack Brav/Init/FatRec)
            is_cleaver_melee = (
                sk is not None and not sk.is_ranged and sk.is_atk
                and killer.main is not None and "Cleaver" in killer.main.wep_types
            )
            if is_cleaver_melee and is_fatality:
                if "perk.rf_sanguinary" in killer.perks and not killer.sanguinary_spent_attack and killer.sanguinary_uses_left > 0:
                    killer.ap = min(killer.dynamic_ap_max(), killer.ap + 3)
                    killer.sanguinary_spent_attack = True
                    killer.sanguinary_uses_left -= 1
                if "perk.rf_bloodlust" in killer.perks:
                    killer.bloodlust_stacks = min(2, killer.bloodlust_stacks + 2)
            if "perk.rf_vanquisher" in killer.perks and 0 <= t < self.n_tiles:
                killer.vanquisher_tiles.add(t)
            if "undead" in killer.flags and killer.side != victim.side:
                for ldr in self.actors:
                    if ldr.alive and ldr.side == killer.side and ldr.pale_leader == 2 and self.tile_dist(killer.tile, ldr.tile) <= 2:
                        killer.hp = min(killer.hp_max, killer.hp + 12)
                        ldr.hp = min(ldr.hp_max, ldr.hp + 8)
                        break

        # Reforged morale cascade (actor.onOtherActorDeath L222-246)
        if victim.effective_tgt_attr() >= 0.5:
            for a in self.actors:
                if not a.alive or a.uid == victim.uid or "undead" in a.flags:
                    continue
                xp_ratio = victim.xp / max(1.0, float(a.xp))
                dist = self.tile_dist(t, a.tile)
                if a.side == victim.side and a.aff_dying:
                    diff = 15.0 - victim.xp * 0.08 * xp_ratio + (dist ** 1.35)
                    self.check_morale(a, -1, diff)
                elif a.side != victim.side and (killer is None or killer.side == a.side):
                    diff = -25.0 + victim.xp * 0.06 * xp_ratio - (dist ** 1.35)
                    if killer is not None and killer.uid == a.uid:
                        diff += 15.0
                    self.check_morale(a, 1, diff)
        self.refresh_public_observations()

    def execute_attack_hit(self, attacker: ActorState, target: ActorState, sk: SkillState, allow_diversion: bool = True, is_free_aoo: bool = False) -> bool:
        with self._unmasked_ground_truth():
            self._mark_bush_reveal(attacker)
            if sk.id != "actives.cascade":
                return self._execute_attack_hit_impl(attacker, target, sk, allow_diversion, is_free_aoo)
            hit = False
            for segment in range(3):
                if not target.alive or not attacker.alive:
                    break
                hit = self._execute_attack_hit_impl(attacker, target, sk, allow_diversion, is_free_aoo, segment != 0) or hit
            return hit

    def _execute_attack_hit_impl(self, attacker: ActorState, target: ActorState, sk: SkillState, allow_diversion: bool = True, is_free_aoo: bool = False, later_hit: bool = False) -> bool:
        if not target.alive or not attacker.alive:
            return False
        if sk.id == "actives.pale_weaken":
            return self._resolve_weaken(attacker, target, sk)

        if not is_free_aoo and self.trace_actions and self.round <= 4:
            self.record_trace(attacker, "attack", sk.id, target.tile)

        # MV_onAttackRolled (`formation_ai.nut:93-105`): melee attack within dist <= 2 involving a field brother sets CompanyContact!
        if (
            not self.company_contact
            and sk.is_atk
            and attacker.side != target.side
            and (not sk.is_ranged and self.tile_dist(attacker.tile, target.tile) <= 2)
            and ((attacker.side == 0 and attacker.faction == 1) or (target.side == 0 and target.faction == 1))
        ):
            self.company_contact = True
            self.contact_tile = target.tile if attacker.side == 0 else attacker.tile

        # Putrid Fly Swarm: +4 Fatigue on any attack skill used while adjacent to hostile undead swarm
        if not is_free_aoo and attacker.fly_swarm_adj > 0 and "undead" not in attacker.flags:
            attacker.fat = min(attacker.fat_max, attacker.fat + 4)

        # Telemetry count (matching mirror_results.jsonl pActual / pPole / pBolt!)
        if not is_free_aoo:
            if "perk.rf_tempo" in attacker.perks:
                attacker.tempo_init += 15
            if attacker.side == 0:
                self.stats["p_actual"] += 1
                if attacker.ideal_range >= 2 and not attacker.is_armed_ranged:
                    self.stats["p_pole"] += 1
                if sk.id == "actives.shoot_bolt":
                    self.stats["p_bolt"] += 1
                elif sk.id in ("actives.quick_shot", "actives.aimed_shot"):
                    self.stats["p_bow"] += 1
            else:
                self.stats["e_actual"] += 1
                if attacker.ideal_range >= 2 and not attacker.is_armed_ranged:
                    self.stats["e_pole"] += 1
                if sk.id == "actives.shoot_bolt":
                    self.stats["e_bolt"] += 1
                elif sk.id in ("actives.quick_shot", "actives.aimed_shot"):
                    self.stats["e_bow"] += 1

        # Ranged astray / cover diversion (MV_getDiversionTarget + Bullseye 2/3 + effects.rf_take_aim)
        astray = False
        used_take_aim = sk.is_ranged and "effects.rf_take_aim" in attacker.effects and attacker.main is not None and attacker.main.is_xbow
        dist_pre = self.tile_dist(attacker.tile, target.tile)
        if allow_diversion and not used_take_aim and self._is_divertable_ranged(attacker, sk, dist_pre):
            blockers = get_ranged_blocked_actors(
                attacker.tile, target.tile, attacker.uid, target.uid,
                self.dist_mat, self.pos_x, self.pos_y, self.levels, self.occ_actor, self.grid_lookup
            )
            if len(blockers) > 0:
                blk_mult = (2.0 / 3.0) if "perk.bullseye" in attacker.perks else 1.0
                if dist_pre == 2 and "perk.rf_nailed_it" in attacker.perks:
                    blk_mult *= 0.50
                if self.rng.randint(1, 100) <= int(math.ceil(75.0 * blk_mult)):
                    astray = True
                    b_uid = int(blockers[self.rng.randint(0, len(blockers) - 1)])
                    target = self.actors[b_uid]
                    if not target.alive:
                        return False

        if not is_free_aoo:
            attacker.used_skill_this_turn = True
            attacker.attacked_this_turn = True
            attacker.sanguinary_spent_attack = False
            # Reforged `perk.rf_sweeping_strikes`: melee AoE sets active (+3 Reach) and registers affected targets
            if "perk.rf_sweeping_strikes" in attacker.perks and not sk.is_ranged and sk.is_aoe:
                attacker.sweeping_strikes_active = True
                attacker.sweeping_strikes_targets.add(target.uid)
            # Reforged `perk.rf_bolster`: unengaged melee attack with weapon reach >= 6 gives adjacent allies positive morale check
            if "perk.rf_bolster" in attacker.perks and not sk.is_ranged and sk.is_atk and self.zoc_count_at(attacker.tile, attacker.side) == 0:
                wep_r = attacker.main.reach if attacker.main is not None else attacker.reach
                if wep_r >= 6:
                    for d_bl in range(6):
                        nb_bl = self.neighbors[attacker.tile, d_bl]
                        if nb_bl >= 0 and self.occ_actor[nb_bl] >= 0:
                            al_bl = self.actors[self.occ_actor[nb_bl]]
                            if al_bl.alive and al_bl.side == attacker.side and al_bl.morale != MORALE_FLEEING and al_bl.morale < MORALE_CONFIDENT:
                                self.check_morale(al_bl, 1, 0.0)
            # Reforged `perk.rf_whirling_death`: Flail attack increments reach stacks (+1 per attack)
            if "perk.rf_whirling_death" in attacker.perks and not sk.is_ranged and attacker.main is not None and "Flail" in attacker.main.wep_types:
                attacker.whirling_death_stacks += 1
            if "perk.rf_the_rush_of_battle" in attacker.perks:
                attacker.rush_battle_stacks = min(5, attacker.rush_battle_stacks + 1)
                attacker.rush_battle_new = min(5, attacker.rush_battle_new + 1)
            if "perk.rf_the_rush_of_battle" in target.perks and target.side != attacker.side:
                target.rush_battle_stacks = min(5, target.rush_battle_stacks + 1)
                target.rush_battle_new = min(5, target.rush_battle_new + 1)
            if "perk.rf_combo" in attacker.perks:
                attacker.combo_ready = not attacker.combo_ready

        # Overwhelm applies on attack attempt if attacker acts before target this round (Reforged max 7 stacks)!
        if "perk.overwhelm" in attacker.perks and not target.is_turn_done and target.side != attacker.side:
            target.overwhelm_stacks = min(7, target.overwhelm_stacks + 1)

        # Graft 1 Bone Spikes (`bgp_graft_bone`): melee attack attempt (hit or miss!) triggers piercing thorns while pool > 0
        pending_thorns = (
            not sk.is_ranged
            and sk.id != "actives.pale_weaken"
            and target.graft_bone_pool > 0
            and target.side != attacker.side
        )
        thorns_dmg = target.graft_bone_thorns if pending_thorns else 0

        to_hit = self.calc_hitchance(attacker, target, sk)
        if astray:
            if target.side == attacker.side and "perk.rf_through_the_ranks" in attacker.perks:
                # Exact Reforged `perk_rf_through_the_ranks`: RangedSkillMult *= 0.50 when rolling against an ally!
                ally_rdef = target.effective_rdef(self.adj_sw_allies(target))
                to_hit = max(5, min(95, int(round(attacker.effective_rsk() * 0.50 + sk.hit_bonus - ally_rdef - 15))))
            else:
                to_hit = max(5, int(to_hit * 0.85))
        roll = self.rng.randint(1, 100)
        is_hit = roll <= to_hit
        if is_hit and target.reroll_def > 0 and self.rng.randint(1, 100) <= target.reroll_def:
            is_hit = self.rng.randint(1, 100) <= to_hit

        if not is_hit:
            if not sk.is_ranged:
                attacker.pale.phase_turns = 0
                if "perk.pale_ud_phase_shift" in target.perks and target.pale.phase_round != self.round:
                    target.pale.phase_round = self.round
                    target.pale.phase_turns = 2
                if self.tile_dist(attacker.tile, target.tile) == 1 and attacker.side != target.side:
                    if "effects.pale_void_duality" in target.effects:
                        attacker.pale.chill_turns = 2
                    if "effects.pale_mist_ward" in target.effects and attacker.uses_fatigue():
                        attacker.fat = min(attacker.fat_max, attacker.fat + 8)
            if not is_free_aoo and attacker.exploit_opponents:
                attacker.exploit_opponents.clear()
            if not is_free_aoo:
                attacker.double_strike_ready = False
                attacker.ghostlike_ready = False
            if used_take_aim:
                attacker.effects.discard("effects.rf_take_aim")
            if "perk.fast_adaption" in attacker.perks:
                attacker.fast_adapt_stacks = min(4, attacker.fast_adapt_stacks + 1)
            # Reforged `perk.rf_survival_instinct`: +1 MissStack (max 5, +2 MDef/RDef each)
            if "perk.rf_survival_instinct" in target.perks and target.uid != attacker.uid:
                target.si_miss_stacks = min(5, target.si_miss_stacks + 1)
            # Reforged `perk.rf_pattern_recognition`: increment exchange counter on melee miss
            if not sk.is_ranged and target.uid != attacker.uid:
                if "perk.rf_pattern_recognition" in attacker.perks:
                    attacker.pattern_recog[target.uid] = attacker.pattern_recog.get(target.uid, 0) + 1
                if "perk.rf_pattern_recognition" in target.perks:
                    target.pattern_recog[attacker.uid] = target.pattern_recog.get(attacker.uid, 0) + 1
            if thorns_dmg > 0 and attacker.alive:
                self._apply_direct_pierce_thorns(target, attacker, thorns_dmg)
            if not sk.is_ranged and attacker.alive:
                attacker.hit_enemies_reach.discard(target.uid)
                if (
                    target.alive
                    and target.morale != MORALE_FLEEING
                    and target.side != attacker.side
                    and "perk.rf_exploit_opening" in target.perks
                ):
                    target.exploit_opponents.add(attacker.uid)
                # Riposte or Reforged `perk.rf_rebuke` counterattack on adjacent melee miss!
                if not sk.ign_rip and target.alive and self.tile_dist(attacker.tile, target.tile) == 1:
                    if "effects.riposte" in target.effects:
                        rip_sk = self._select_aoo_skill(target)
                        if rip_sk is not None:
                            self.execute_attack_hit(target, attacker, rip_sk, allow_diversion=False, is_free_aoo=True)
                    elif not is_free_aoo and "perk.rf_rebuke" in target.perks and target.has_zoc():
                        reb_sk = self._select_aoo_skill(target)
                        if reb_sk is not None:
                            has_sh = target.has_shield
                            if has_sh or ("undead" in target.flags or target.fat_max - target.fat >= reb_sk.fat):
                                reb_chance = 40 if has_sh else 25
                                if self.rng.randint(1, 100) <= reb_chance:
                                    if not has_sh and "undead" not in target.flags and not self.check_morale(target, 0, 0.0):
                                        target.fat = min(target.fat_max, target.fat + reb_sk.fat)
                                    self.execute_attack_hit(target, attacker, reb_sk, allow_diversion=False, is_free_aoo=True)
            return False

        # Hit landed!
        phase_attack = not sk.is_ranged and attacker.pale.phase_turns > 0
        adjacent_enemy = attacker.side != target.side and self.tile_dist(attacker.tile, target.tile) == 1
        if sk.id not in ZERO_WEAPON_DMG_ATTACK_IDS and self._block_ghost_hit(attacker, target, sk, later_hit):
            if not sk.is_ranged:
                attacker.pale.phase_turns = 0
            if adjacent_enemy and "effects.pale_void_duality" in target.effects:
                attacker.pale.chill_turns = 2
            attacker.fast_adapt_stacks = 0
            return True
        has_exploit_hit = "perk.rf_exploit_opening" in attacker.perks and target.uid in attacker.exploit_opponents
        if not is_free_aoo and attacker.exploit_opponents:
            attacker.exploit_opponents.clear()
        orig_target_tile = target.tile
        if sk.id == "actives.wolf_bite":
            attacker.wolf_bite_used_this_turn = True
        if not is_free_aoo and not sk.is_ranged and attacker.main is not None and "Sword" in attacker.main.wep_types and (attacker.main.is_2h or attacker.off is None):
            attacker.passing_step_ready = True
        if used_take_aim:
            attacker.effects.discard("effects.rf_take_aim")
        attacker.fast_adapt_stacks = 0
        if not sk.is_ranged:
            attacker.hit_enemies_reach.add(target.uid)
            target.formidable_unregistered.add(attacker.uid)
            if "perk.reach_advantage" in attacker.perks and attacker.main is not None and attacker.main.is_2h:
                attacker.reach_adv_stacks = min(5, attacker.reach_adv_stacks + 1)

        # Friendly fire check (split active AoE friendly fire vs ranged cover diversion scatter!)
        if attacker.side == target.side:
            if attacker.side == 0:
                self.stats["p_ff"] += 1
                if astray:
                    self.stats["p_div_ff"] += 1
                else:
                    self.stats["p_aoe_ff"] += 1
            else:
                self.stats["e_ff"] += 1
                if astray:
                    self.stats["e_div_ff"] += 1
                else:
                    self.stats["e_aoe_ff"] += 1

        # Compute actual rolled HP & Armor damage
        is_head = False
        if sk.id in ZERO_WEAPON_DMG_ATTACK_IDS:
            hp_inflicted = 0
            arm_inflicted = 0
        else:
            is_nat_bite = sk.id in ("actives.wolf_bite", "actives.rf_vampire_bite", "actives.rf_zombie_orc_bite")
            nat_arm_mult = attacker.dmg_arm_mult
            nat_hc = attacker.head_chance
            if is_nat_bite:
                d_min, d_max, nat_arm_mult, nat_hc = self._resolve_natural_bite_props(attacker, sk)
            elif sk.id == "actives.pale_corpse_shot":
                d_min, d_max = 20, 30
            elif sk.id == "actives.rf_ethereal_bite":
                d_min, d_max = 15, 25
            else:
                d_min = attacker.dmg_min
                d_max = attacker.dmg_max
                if d_max <= 1 and attacker.main is not None:
                    d_min, d_max = attacker.main.dmg_min, attacker.main.dmg_max
                if d_max < d_min:
                    d_max = d_min
                if sk.cls in ("rf_halberd_sunder_skill", "rf_great_cleave_skill"):
                    d_min += 20
                    d_max += 20
            if sk.id == "actives.pale_ghost_touch":
                d_min, d_max = 15, 25
            elif sk.id == "actives.pale_nether_step" and attacker.main is not None:
                d_min, d_max = attacker.main.dmg_min, attacker.main.dmg_max
            raw_reg = float(self.rng.randint(max(1, d_min), max(1, d_max)))
            raw_arm = float(self.rng.randint(max(1, d_min), max(1, d_max)))
            if not is_nat_bite and sk.id not in ("actives.pale_corpse_shot", "actives.rf_ethereal_bite") and attacker.main is not None and not attacker.main.is_2h and attacker.off is None and not attacker.main.is_ranged and attacker.dmg_max <= attacker.main.dmg_max:
                raw_reg *= 1.25
                raw_arm *= 1.25

            _ravg, dmg_mult, reg_mult, arm_mult, dir_frac, _recv_tot_unused, _p_head_unused, h_mult_base = self._compute_attack_damage_inputs(attacker, target, sk)
            # Add combat-specific perks not in preview (`has_exploit_hit`) and `effects.pale_bound_soul` (-20% vs Chief)
            if has_exploit_hit and not ("perk.rf_exploit_opening" in attacker.perks and target.uid in attacker.exploit_opponents):
                dmg_mult *= 1.20
            if "effects.pale_bound_soul" in attacker.effects and "isChief" in target.flags:
                dmg_mult *= 0.80
            # Exact `special.rf_direct_damage_limiter` stochastic roll when unclamped direct > 0.95
            if sk.dir_mult < 1.0 and dir_frac > 0.95:
                exc_p = min(0.95, (dir_frac - 0.95) / 0.05)
                dir_frac = 1.0 if self.rng.random() < exc_p else 0.95

            dist_hit = self.tile_dist(attacker.tile, target.tile)
            wd_head = 0
            if not sk.is_ranged and "perk.rf_whirling_death" in attacker.perks and attacker.main is not None and "Flail" in attacker.main.wep_types and attacker.main.is_2h:
                rd_wd = attacker.effective_reach(False, sk.id) - target.effective_reach(True)
                if rd_wd > 0:
                    wd_head = rd_wd * 10
            eff_hc = 0 if sk.id == "actives.rf_arrow_to_the_knee" else (
                nat_hc if is_nat_bite else (
                    attacker.head_chance + wd_head + (
                        25 if (sk.is_ranged and "perk.rf_iron_sights" in attacker.perks and attacker.main is not None and (attacker.main.is_xbow or attacker.main.is_firearm)) else 0
                    ) + (
                        20 if (not sk.is_ranged and dist_hit == 2 and "perk.rf_leverage" in attacker.perks) else 0
                    ) + (
                        15 if (not sk.is_ranged and "perk.rf_bear_down" in attacker.perks and attacker.main is not None and "Mace" in attacker.main.wep_types and (target.is_stunned or target.daze_turns > 0 or target.stagger_turns > 0 or target.is_rooted or target.rattled_turns > 0)) else 0
                    )
                )
            )
            if attacker.head_hunter_ready and "perk.head_hunter" in attacker.perks and not is_nat_bite:
                is_head = True
                attacker.head_hunter_ready = False
            else:
                is_head = (sk.id in ("actives.lash", "actives.rf_lash_pole")) or (self.rng.randint(1, 100) <= eff_hc)
                if not is_head and "perk.head_hunter" in attacker.perks and not is_nat_bite:
                    attacker.head_hunter_ready = True

            part_cur_pre = target.head_armor if is_head else target.body_armor
            extra_recv = 1.0
            if target.possessed_turns > 0 and target.possess_will > 0:
                poss_red = min(0.30, max(0.0, (target.possess_will / 4.0 - 5.0) / 100.0))
                extra_recv *= 1.0 - poss_red

            # Bone Armor pool (`bgp_graft_bone`) absorbs incoming raw damage first
            if target.graft_bone_pool > 0 and raw_reg > 0:
                absorb = min(float(target.graft_bone_pool), raw_reg)
                ratio = max(0.0, (raw_reg - absorb) / raw_reg)
                raw_reg -= absorb
                raw_arm *= ratio
                target.graft_bone_pool = max(0, int(round(target.graft_bone_pool - absorb)))

            # Champion Lich Ward (`pale_lich_ward`): while promoted Lich is alive, Chief's first hit taken each round has -20 dmg & no head crit!
            lich_ward_triggered = False
            if (
                "isChief" in target.flags
                and self.lich_uid >= 0
                and self.actors[self.lich_uid].alive
                and self.actors[self.lich_uid].is_promoted_lich
                and self.lich_ward_used_round != self.round
                and attacker.side != target.side
            ):
                self.lich_ward_used_round = self.round
                lich_ward_triggered = True
                raw_reg = max(1.0, raw_reg - 20.0)
                raw_arm = max(0.0, raw_arm - 20.0)

            part_idx = 1 if is_head else 0
            dmg_reg_in = raw_reg * reg_mult * dmg_mult
            dmg_arm_in = raw_arm * arm_mult * dmg_mult
            h_m = 1.0 if lich_ward_triggered else attacker.head_mult
            hp_inflicted, hit_arm_loss = self.calc_hit_damage_received(
                target, attacker, sk, part_idx, dmg_reg_in, dmg_arm_in, dir_frac,
                head_mult=h_m, consume_soften=True, apply_before_recv=True, extra_recv_tot=extra_recv,
            )
            if hit_arm_loss > 0:
                hit_arm_applied = self._damage_part_armor(target, is_head, hit_arm_loss)
            else:
                hit_arm_applied = 0
            # Curse of Ages armor decay (`bgp_curse_of_ages_effect`): decays remaining hit-part armor AFTER normal hit armor damage!
            curse_decay_arm = 0
            if target.curse_turns > 0 and attacker.side != target.side:
                decay = 10 + (target.curse_will // 4)
                curse_decay_arm = self._damage_part_armor(target, is_head, decay)
            arm_inflicted = curse_decay_arm + hit_arm_applied
            if sk.id == "actives.pale_corpse_shot":
                target.shot_mark_turns = max(target.shot_mark_turns, 2)
                self.mark_aura_dirty()
                self.refresh_auras()

            # Reforged `perk.rf_dismantle`: Axe cut armor hit adds dismantled stack (+20% direct dmg)
            if "perk.rf_dismantle" in attacker.perks and not sk.is_ranged and attacker.main is not None and "Axe" in attacker.main.wep_types and hit_arm_applied > 0 and part_cur_pre > 0:
                if self.rng.random() * 100.0 <= 100.0 * hit_arm_applied / float(max(1, part_cur_pre)):
                    if is_head:
                        target.dismantled_head += 1
                    else:
                        target.dismantled_body += 1
                    target.effects.add("effects.rf_dismantled")

            # Reforged `perk.rf_soul_link`: redirect ceil(0.6667 * hp_inflicted) to linked ally
            if hp_inflicted > 0 and "perk.rf_soul_link" in target.perks:
                linked = next((o for o in self.actors if o.alive and o.side == target.side and o.uid != target.uid and "perk.rf_soul_link" in o.perks), None)
                if linked is not None:
                    redir = int(math.ceil(hp_inflicted * 0.6667))
                    if redir > 0:
                        self._apply_direct_spell_hp(attacker, linked, redir)

            # Update combat exchange counters on hit (`rf_survival_instinct`, `rf_pattern_recognition`, `rf_double_strike`, `rf_ghostlike`)
            if "perk.rf_survival_instinct" in target.perks and target.uid != attacker.uid:
                target.si_hit_stacks = min(2, target.si_hit_stacks + 1)
            if not sk.is_ranged and target.uid != attacker.uid:
                if "perk.rf_pattern_recognition" in attacker.perks:
                    attacker.pattern_recog[target.uid] = attacker.pattern_recog.get(target.uid, 0) + 1
                if "perk.rf_pattern_recognition" in target.perks:
                    target.pattern_recog[attacker.uid] = target.pattern_recog.get(attacker.uid, 0) + 1
            if not is_free_aoo:
                if not sk.is_ranged and "perk.rf_double_strike" in attacker.perks:
                    attacker.double_strike_ready = not attacker.double_strike_ready
                attacker.ghostlike_ready = False

        # Apply target fatigue per hit (only when target uses fatigue)
        if target.uses_fatigue():
            fat_hit = int(round(4.0 * attacker.fat_dealt_mult))
            if attacker.main is not None and "Mace" in attacker.main.wep_types:
                fat_hit += 8 if attacker.main.is_2h else 5
            target.fat = min(target.fat_max, target.fat + fat_hit)

        if phase_attack:
            attacker.pale.phase_turns = 0
        if adjacent_enemy and "effects.pale_void_duality" in target.effects:
            attacker.pale.chill_turns = 2
        if (hp_inflicted > 0 or arm_inflicted > 0) and "perk.pale_ud_ethereal_veil" in target.perks:
            target.pale.ether_hit = True
            target.pale.ether_stacks = 0
            if hp_inflicted > 0 and adjacent_enemy and attacker.uses_fatigue():
                attacker.pale.numb_turns = max(attacker.pale.numb_turns, 1 if attacker.is_turn_done else 2)
        if adjacent_enemy and hp_inflicted + arm_inflicted > 0 and target.pale.followers & PALE_FOLLOWER_EMBALMER_MASTER:
            for tile in self.neighbors[target.tile]:
                if tile < 0 or self.occ_actor[tile] < 0:
                    continue
                enemy = self.actors[self.occ_actor[tile]]
                if enemy.alive and enemy.side != target.side and enemy.uses_fatigue():
                    enemy.fat = min(enemy.fat_max, enemy.fat + 6)
        # Record damage telemetry
        pre_hp = target.hp
        actual_hp_loss = min(pre_hp, hp_inflicted)
        target.hp -= actual_hp_loss
        self._try_ghost_reform(target)
        actual_hp_loss = max(0, pre_hp - target.hp)
        if target.hp <= 0 and "perk.pale_ud_unlife" in target.perks and not target.unlife_spent:
            target.unlife_spent = True
            target.hp = max(1, int(math.floor(target.hp_max * 0.30)))
            target.bleed_stacks.clear()
            target.goblin_poison_turns = 0
            target.effects.discard("effects.goblin_poison")
            target.undead_poison_turns = 0
            target.effects.discard("effects.bgp_undead_poison")
            actual_hp_loss = max(0, pre_hp - target.hp)
        elif target.hp <= 0 and "perk.nine_lives" in target.perks and not target.nine_lives_spent:
            target.nine_lives_spent = True
            target.nine_lives_active = True
            target.hp = self.rng.randint(11, 15)
            target.bleed_stacks.clear()
            actual_hp_loss = pre_hp - target.hp

        if attacker.side != target.side:
            tot_d = actual_hp_loss + arm_inflicted
            if attacker.side == 0:
                self.stats["p_dmg"] += tot_d
                self.stats["p_hp_dmg"] += actual_hp_loss
                self.stats["p_arm_dmg"] += arm_inflicted
                u_stat = self.stats["unit_dmg"].setdefault(attacker.uid, [0, 0, 0])
                u_stat[0] += actual_hp_loss
                u_stat[1] += arm_inflicted
            else:
                self.stats["e_dmg"] += tot_d
                self.stats["e_hp_dmg"] += actual_hp_loss
                self.stats["e_arm_dmg"] += arm_inflicted
                if "isChief" in target.flags:
                    self.stats["chief_hits"] += 1

        if thorns_dmg > 0 and attacker.alive:
            self._apply_direct_pierce_thorns(target, attacker, thorns_dmg)

        if target.hp > 0 and not sk.is_ranged and attacker.side != target.side:
            edge = int(attacker.effective_bravery() * 0.08) if sk.is_wep and "perk.pale_ud_ghastly_edge" in attacker.perks else 0
            cold = 12 if "effects.pale_cold_pierce" in attacker.effects and (self.low_morale(target)
                                                                            or not (target.turn_started or target.is_turn_done)) else 0
            if edge + cold > 0:
                self._apply_direct_spell_hp(attacker, target, edge + cold)
                if not target.alive:
                    return True
        # Necrosavant / Blood Sucking (`racial.vampire`) lifesteal on melee HP damage dealt
        if actual_hp_loss > 0 and not sk.is_ranged and "racial.vampire" in attacker.perks and attacker.alive:
            attacker.hp = min(attacker.hp_max, attacker.hp + actual_hp_loss)

        if target.hp <= 0:
            is_decap = sk.id in ("actives.decapitate", "actives.exesword_decapitate") and "skeleton" not in target.flags
            # Exact BB fatality check: decapitate or overkill / head kill / 35% base fatality chance on non-skeletons
            is_fatality = is_decap or (
                "skeleton" not in target.flags and "ghost" not in target.flags
                and (hp_inflicted >= pre_hp + 10 or (is_head and hp_inflicted >= 20) or self.rng.randint(1, 100) <= 35)
            )
            self._on_actor_killed(attacker, target, decapitated=is_decap, sk=sk, is_fatality=is_fatality)
            # Reforged `rf_pummel` steps attacker into target's tile even when target dies on the hit!
            if sk.id == "actives.rf_pummel" and attacker.alive and not attacker.is_rooted and self.occ_actor[orig_target_tile] < 0 and self.static_blocked[orig_target_tile] == 0:
                self.occ_actor[attacker.tile] = -1
                self.occ_actor[orig_target_tile] = attacker.uid
                attacker.tile = orig_target_tile
                attacker.tiles_moved_this_turn += 1
                self.mark_pos_dirty()
                self.refresh_auras()
            return True

        # Post-hit status effects, injuries, & morale check (exact MV actor.nut OnHitBaseDifficulty = -40 & RF perk_fearsome = 0.20 * effective_bravery)!
        if actual_hp_loss >= 1 and "perk.fearsome" in attacker.perks and "undead" not in target.flags:
            diff_hit = -40.0 * (1.0 - target.hp_pct) - max(0.0, attacker.effective_bravery() * 0.20)
            self.check_morale(target, -1, diff_hit)
        elif actual_hp_loss >= 15 and "undead" not in target.flags:
            diff_hit = -40.0 * (1.0 - target.hp_pct)
            self.check_morale(target, -1, diff_hit)

        # Reforged `perk.rf_from_all_sides`: Flail hit adds +1 stack (+2 on head hit) of `effects.rf_from_all_sides` (-5 MDef/RDef per stack)
        if not sk.is_ranged and "perk.rf_from_all_sides" in attacker.perks and attacker.main is not None and "Flail" in attacker.main.wep_types:
            target.from_all_sides_stacks += 2 if is_head else 1
            target.effects.add("effects.rf_from_all_sides")

        # Summoned Rank-2 Fallen Hero `perk.rf_terrifying_visage`: on HP damage dealt, failed morale check horrifies (1-turn stun)!
        if actual_hp_loss >= 1 and "perk.rf_terrifying_visage" in attacker.perks and "undead" not in target.flags and not target.imm_stun:
            if self.check_morale(target, -1, -5.0):
                target.stun_turns = max(target.stun_turns, 1)
                self.update_zoc_flag(target)

        # MV/Reforged Combat Injuries + `rf_undead_injury_receiver` (1.33x threshold for zombies/skeletons) + weighted formula `(adj_thresh/loss_ratio)^(4*loss_ratio)`
        can_injure = (
            "undead" not in target.flags
            or ("ghost" not in target.flags and "ghoul" not in target.flags and "vampire" not in target.flags)
        )
        inj_thresh = 0.125 if sk.id in ("actives.gash", "actives.rf_gouge") else 0.25
        if "perk.crippling_strikes" in attacker.perks:
            inj_thresh *= 0.66
        if not sk.is_ranged and "perk.rf_bear_down" in attacker.perks and attacker.main is not None and "Mace" in attacker.main.wep_types and (target.is_stunned or target.daze_turns > 0 or target.stagger_turns > 0 or target.is_rooted or target.rattled_turns > 0):
            inj_thresh *= 0.66
        if "undead" in target.flags:
            inj_thresh *= 1.33
        if is_head:
            inj_thresh *= 1.25
        loss_ratio = actual_hp_loss / float(max(1, target.hp_max))
        if can_injure and actual_hp_loss >= 10 and loss_ratio >= inj_thresh and target.injury_count < 3:
            # In MV/RF, any hit exceeding >=1 eligible injury threshold guarantees an injury weighted by (adj_thresh / loss_ratio)^(4 * loss_ratio)
            target.injury_count += 1

        # P0 `perk.pale_ud_plague`: living non-poison-immune target gets `effects.bgp_undead_poison` (-2 AP, 0.85x dmg, 2 turns)
        if "perk.pale_ud_plague" in attacker.perks and "undead" not in target.flags and attacker.side != target.side and (actual_hp_loss > 0 or arm_inflicted > 0):
            target.undead_poison_turns = max(target.undead_poison_turns, 2)
            target.effects.add("effects.bgp_undead_poison")

        # Reforged `special/double_grip.nut`: double-grip Mace inflicts Dazed on HP damage >= 6
        if not sk.is_ranged and actual_hp_loss >= 6 and not target.imm_daze and attacker.main is not None and "Mace" in attacker.main.wep_types and not attacker.main.is_2h and attacker.off is None:
            target.daze_turns = max(target.daze_turns, 2)
            target.effects.add("effects.dazed")

        # Reforged `perk.rf_rattle`: Hammer blunt hit inflicts `effects.rf_rattled` (-3 Reach)
        if not sk.is_ranged and "perk.rf_rattle" in attacker.perks and attacker.main is not None and "Hammer" in attacker.main.wep_types:
            target.rattled_turns = max(target.rattled_turns, 1)
            target.effects.add("effects.rf_rattled")

        # Reforged `perk.rf_wear_them_down`: melee hit applies `effects.rf_worn_down`
        if not sk.is_ranged and "perk.rf_wear_them_down" in attacker.perks:
            target.worn_down_turns = max(target.worn_down_turns, 1)
            target.effects.add("effects.rf_worn_down")

        # Skill-specific CC (Stun, Daze, Stagger, Bleed, Disarm, Soul Strike, Concussive Strikes)
        has_indom = "effects.indomitable" in target.effects
        if "perk.rf_concussive_strikes" in attacker.perks and attacker.main is not None and "Mace" in attacker.main.wep_types and attacker.main.is_2h and not sk.is_ranged:
            if not target.imm_daze:
                target.daze_turns = max(target.daze_turns, 2)
            if is_head and not target.imm_stun and not has_indom:
                target.stun_turns = max(target.stun_turns, 1)
                self.update_zoc_flag(target)
        if sk.id in ("actives.knock_out", "actives.strike_down") and not target.imm_stun and not has_indom:
            if sk.id == "actives.strike_down" or self.rng.randint(1, 100) <= 75:
                target.stun_turns = max(target.stun_turns, 1)
                target.effects.discard("effects.shieldwall")
                target.effects.discard("effects.spearwall")
                target.effects.discard("effects.riposte")
                self.update_zoc_flag(target)
        elif sk.id == "actives.pale_soul_strike":
            # Exact `pale_soul_strike.nut`: +5 Fat, Daze (unless imm_daze), Prey mark (ALWAYS regardless of Daze immunity!), and floor(Will * 0.20) direct damage!
            if target.uses_fatigue():
                target.fat = min(target.fat_max, target.fat + 5)
            if not target.imm_daze:
                target.daze_turns = max(target.daze_turns, 2)
                target.effects.add("effects.dazed")
            if target.side != attacker.side:
                dur_ps = 2 + (1 if "perk.bgp_necro_grandmaster" in attacker.perks else 0)
                for other in self.actors:
                    if other.uid != target.uid and other.prey_turns > 0:
                        other.prey_turns = 0
                target.prey_turns = max(target.prey_turns, dur_ps)
                target.effects.add("effects.pale_prey")
            w_ps = max(0, attacker.will if attacker.will > 0 else attacker.brav - 20)
            bonus_ps = int(math.floor(w_ps * 0.20))
            if bonus_ps > 0 and target.alive:
                self._apply_direct_spell_hp(attacker, target, bonus_ps)
        elif sk.id in ("actives.cudgel", "actives.rf_shield_bash", "actives.rf_deep_impact") and not target.imm_daze:
            target.daze_turns = max(target.daze_turns, 2)
            target.effects.add("effects.dazed")
        elif sk.id == "actives.rf_pummel":
            target.stagger_turns = max(target.stagger_turns, 2)
            self.knockback_target(attacker, target)
            if attacker.alive and not attacker.is_rooted and self.occ_actor[orig_target_tile] < 0 and self.static_blocked[orig_target_tile] == 0:
                self.occ_actor[attacker.tile] = -1
                self.occ_actor[orig_target_tile] = attacker.uid
                attacker.tile = orig_target_tile
                attacker.tiles_moved_this_turn += 1
                self.mark_pos_dirty()
                self.refresh_auras()
        elif sk.id in ("actives.smite", "actives.shatter", "actives.rf_ethereal_bite"):
            target.stagger_turns = max(target.stagger_turns, 2)
            if sk.id == "actives.shatter":
                self.knockback_target(attacker, target)
        elif sk.id == "actives.rf_arrow_to_the_knee":
            if "undead" not in target.flags:
                target.stagger_turns = max(target.stagger_turns, 2)
                target.knee_arrow_turns = max(target.knee_arrow_turns, 2)
                target.effects.add("effects.rf_arrow_to_the_knee")
        elif sk.id == "actives.repel":
            target.stagger_turns = max(target.stagger_turns, 2)
            self.knockback_target(attacker, target)
        elif sk.id in ("actives.knock_back", "actives.shoot_stake"):
            self.knockback_target(attacker, target)
        elif sk.id == "actives.hook":
            target.stagger_turns = max(target.stagger_turns, 2)
            self.pull_target(attacker, target)
        elif sk.id == "actives.rf_hook_shield":
            if "effects.shieldwall" in target.effects:
                target.effects.discard("effects.shieldwall")
            else:
                target.stagger_turns = max(target.stagger_turns, 1)
        elif sk.id == "actives.disarm" and not target.imm_disarm:
            target.disarm_turns = max(target.disarm_turns, 1)
            self.update_zoc_flag(target)

        if actual_hp_loss >= 6 and "undead" not in target.flags:
            if not target.imm_bleed and sk.id in ("actives.cleave", "actives.rf_great_cleave", "actives.rf_heavy_cleave", "actives.rf_voulge_cleave", "actives.rf_gouge", "actives.rupture", "actives.gash", "actives.lash", "actives.rf_lash_pole"):
                n_bld = 3 if sk.id == "actives.gash" else 1
                thr_mor = 6 if "perk.hold_out" in target.perks else 3
                for _ in range(n_bld):
                    target.bleed_stacks.append(2)
                    target.bleed_added_this_turn += 1
                    if target.bleed_added_this_turn == thr_mor:
                        self.check_morale(target, -1, -40.0 * (1.0 - target.hp_pct))
            if "goblin" in attacker.cls and "effects.goblin_poison" not in target.effects:
                target.goblin_poison_turns = max(target.goblin_poison_turns, 2)
                target.effects.add("effects.goblin_poison")
            if sk.id == "actives.spider_bite" and "undead" not in target.flags:
                # Webknecht `spider_poison`: 5 HP/turn for 3 turns on >= 6 HP damage (no AP drop)
                target.bleed_stacks.append(3)
            if sk.id == "actives.hyena_bite" and "undead" not in target.flags and ("high" in attacker.cls or "frenzied" in attacker.cls):
                # Frenzied Hyena bleed on >= 6 HP damage
                target.bleed_stacks.append(2)

        return True

    def knockback_target(self, pusher: ActorState, target: ActorState) -> int:
        """Push `target` 1 hex away from `pusher` if not immune/rooted/Indomitable; return new tile or -1."""
        if not target.alive or target.imm_kb or target.is_rooted or "effects.indomitable" in target.effects:
            return -1
        orig_t = target.tile
        cur_d = self.tile_dist(pusher.tile, orig_t)
        # Prefer exact straight-line push direction if adjacent
        push_t = -1
        for d in range(6):
            if self.neighbors[pusher.tile, d] == orig_t:
                cand = self.neighbors[orig_t, d]
                if cand >= 0 and self.occ_actor[cand] < 0 and self.static_blocked[cand] == 0 and int(self.levels[cand]) - int(self.levels[orig_t]) <= 1:
                    push_t = cand
                break
        if push_t < 0:
            for d in range(6):
                nb = self.neighbors[orig_t, d]
                if nb >= 0 and self.occ_actor[nb] < 0 and self.static_blocked[nb] == 0 and int(self.levels[nb]) - int(self.levels[orig_t]) <= 1:
                    if self.tile_dist(pusher.tile, nb) > cur_d:
                        push_t = nb
                        break
        if push_t < 0:
            return -1
        lvl_drop = int(self.levels[orig_t]) - int(self.levels[push_t])
        self.occ_actor[orig_t] = -1
        self.occ_actor[push_t] = target.uid
        target.tile = push_t
        target.effects.discard("effects.shieldwall")
        target.effects.discard("effects.spearwall")
        target.effects.discard("effects.riposte")
        if "undead" not in target.flags:
            target.fat = min(target.fat_max, target.fat + 10)
        if lvl_drop >= 2:
            self._apply_direct_spell_hp(pusher, target, 10 * (lvl_drop - 1))
        self.mark_pos_dirty()
        self.refresh_auras()
        self.refresh_public_observations()
        return push_t

    def pull_target(self, puller: ActorState, target: ActorState) -> int:
        """Pull `target` 1 hex closer to `puller` (`actives.hook`) if not immune/rooted/Indomitable; return new tile or -1."""
        if not target.alive or target.imm_kb or target.is_rooted or "effects.indomitable" in target.effects:
            return -1
        orig_t = target.tile
        cur_d = self.tile_dist(puller.tile, orig_t)
        if cur_d <= 1:
            return -1
        pull_t = -1
        for d in range(6):
            nb = self.neighbors[puller.tile, d]
            if nb >= 0 and self.occ_actor[nb] < 0 and self.static_blocked[nb] == 0:
                if self.tile_dist(nb, orig_t) == 1 and abs(int(self.levels[nb]) - int(self.levels[puller.tile])) <= 1 and int(self.levels[nb]) - int(self.levels[orig_t]) <= 1:
                    pull_t = nb
                    break
        if pull_t < 0:
            return -1
        lvl_drop = int(self.levels[orig_t]) - int(self.levels[pull_t])
        self.occ_actor[orig_t] = -1
        self.occ_actor[pull_t] = target.uid
        target.tile = pull_t
        target.effects.discard("effects.shieldwall")
        target.effects.discard("effects.spearwall")
        target.effects.discard("effects.riposte")
        if "undead" not in target.flags:
            target.fat = min(target.fat_max, target.fat + 10)
        if lvl_drop >= 2:
            self._apply_direct_spell_hp(puller, target, 10 * (lvl_drop - 1))
        self.mark_pos_dirty()
        self.refresh_auras()
        self.refresh_public_observations()
        return pull_t

    def execute_split_shield(self, attacker: ActorState, target: ActorState, sk: SkillState) -> bool:
        with self._unmasked_ground_truth():
            self._mark_bush_reveal(attacker)
            return self._execute_split_shield_impl(attacker, target, sk)

    def _execute_split_shield_impl(self, attacker: ActorState, target: ActorState, sk: SkillState) -> bool:
        """Exact Reforged `split_shield.nut`: 100% guaranteed hit against target's offhand shield."""
        if not target.alive or not attacker.alive or target.off is None or not target.off.is_shield or target.off.cond <= 0:
            return False
        if attacker.main is None or attacker.main.shield_dmg <= 0:
            return False

        if self.trace_actions and self.round <= 4:
            self.record_trace(attacker, "attack", sk.id, target.tile)
        if (
            not self.company_contact
            and attacker.side != target.side
            and self.tile_dist(attacker.tile, target.tile) <= 2
            and ((attacker.side == 0 and attacker.faction == 1) or (target.side == 0 and target.faction == 1))
        ):
            self.company_contact = True
            self.contact_tile = target.tile if attacker.side == 0 else attacker.tile

        if attacker.fly_swarm_adj > 0 and "undead" not in attacker.flags:
            attacker.fat = min(attacker.fat_max, attacker.fat + 4)

        if attacker.side == 0:
            self.stats["p_actual"] += 1
            self.stats["p_split_sh"] += 1
            if attacker.ideal_range >= 2 and not attacker.is_armed_ranged:
                self.stats["p_pole"] += 1
        else:
            self.stats["e_actual"] += 1
            self.stats["e_split_sh"] += 1
            if attacker.ideal_range >= 2 and not attacker.is_armed_ranged:
                self.stats["e_pole"] += 1

        if "perk.overwhelm" in attacker.perks and not target.is_turn_done and target.side != attacker.side:
            target.overwhelm_stacks = min(7, target.overwhelm_stacks + 1)

        pending_thorns = target.graft_bone_pool > 0 and target.side != attacker.side
        thorns_dmg = target.graft_bone_thorns if pending_thorns else 0

        raw_sd = int(attacker.main.shield_dmg)
        dmg = max(1, int(round(raw_sd * 0.5))) if target.spec_shield else max(1, raw_sd)
        old_sh = target.off
        target.off.cond = max(0, target.off.cond - dmg)
        if target.off.cond <= 0:
            sh_mult = (1.25 if target.spec_shield else 1.0) * target._champion_def_mult()
            target.mdef -= int(math.floor(old_sh.mdef * sh_mult))
            target.rdef -= int(math.floor(old_sh.rdef * sh_mult))
            target.def_ri = max(0, target.def_ri - 2)
            target.off = None
            target.effects.discard("effects.shieldwall")
            target.skills.pop("actives.shieldwall", None)
            target.skills.pop("actives.knock_back", None)
            target.skills.pop("actives.rf_shield_bash", None)
            target.skills.pop("actives.rf_cover_ally", None)
            self.mark_pos_dirty()

        if attacker.exploit_opponents:
            attacker.exploit_opponents.clear()
        attacker.fast_adapt_stacks = 0
        attacker.hit_enemies_reach.add(target.uid)
        target.formidable_unregistered.add(attacker.uid)
        if "perk.reach_advantage" in attacker.perks and attacker.main is not None and attacker.main.is_2h:
            attacker.reach_adv_stacks = min(5, attacker.reach_adv_stacks + 1)

        if target.uses_fatigue():
            # Exact Reforged `split_shield.nut::RF_getFatigueDamage()`: target fatigue increases by weapon shieldDamage!
            fat_hit = max(1, int(round(float(attacker.main.shield_dmg))))
            target.fat = min(target.fat_max, target.fat + fat_hit)

        if thorns_dmg > 0 and attacker.alive:
            self._apply_direct_pierce_thorns(target, attacker, thorns_dmg)

        return True

    @staticmethod
    def low_morale(actor: ActorState) -> bool:
        return actor.morale != MORALE_IGNORE and actor.morale < MORALE_STEADY

    def _test_morale(self, actor: ActorState, modifier: int = 0) -> bool:
        if not actor.alive or actor.morale == MORALE_IGNORE:
            return False
        threshold = actor.effective_bravery() + modifier
        for tile in self.neighbors[actor.tile]:
            if tile >= 0 and self.occ_actor[tile] >= 0:
                neighbor = self.actors[self.occ_actor[tile]]
                if neighbor.alive and neighbor.morale != MORALE_FLEEING:
                    threshold += 3 if actor.side == neighbor.side else -3
        return self.rng.randint(1, 100) <= min(95, threshold)

    def _block_ghost_hit(self, caster: ActorState, target: ActorState, skill: SkillState, later_hit: bool) -> bool:
        if target.pale.ward > 0:
            if later_hit:
                return False
            target.pale.ward -= 1
            return True
        if (skill.is_ranged or "actives.pale_banshee_wail" not in target.skills
                or target.pale.banshee_veil_round == self.round or not self.low_morale(caster)):
            return False
        target.pale.banshee_veil_round = self.round
        return not self._test_morale(caster, -5 if "trait.pale_ghost_wailing" in target.effects else 0)

    @staticmethod
    def _try_ghost_reform(actor: ActorState) -> None:
        if actor.hp > 0 or actor.pale.reform_spent or "perk.pale_ud_ghost_reform" not in actor.perks:
            return
        actor.pale.reform_spent = True
        actor.hp = max(1, actor.hp_max * 30 // 100)
        actor.bleed_stacks.clear()
        actor.goblin_poison_turns = actor.undead_poison_turns = 0
        actor.effects.difference_update(("effects.goblin_poison", "effects.bgp_undead_poison"))
        actor.pale.ward = min(3, actor.pale.ward + 1)

    def _pale_soul_fear_count(self, actor: ActorState) -> int:
        if "perk.pale_ud_soul_fear" not in actor.perks:
            return 0
        return min(4, sum(e.alive and actor.side != e.side and self.low_morale(e)
                          and self.tile_dist(actor.tile, e.tile) <= 3 for e in self.actors))

    def _spread_ghost_grief(self, actor: ActorState) -> None:
        if "effects.pale_grief_echo" in actor.effects:
            for enemy in self.actors:
                if enemy.alive and enemy.side != actor.side and self.low_morale(enemy) and self.tile_dist(actor.tile, enemy.tile) <= 3:
                    enemy.pale.malaise = True

    def ghost_skill_target(self, actor: ActorState, sk: SkillState, target: Optional[ActorState]) -> int:
        if sk.id == "actives.pale_banshee_wail":
            return actor.tile if not actor.pale.banshee_used else -1
        if target is None or not target.alive or target.side == actor.side:
            return -1
        distance = self.tile_dist(actor.tile, target.tile)
        if not sk.min_r <= distance <= sk.max_r or abs(int(self.levels[actor.tile]) - int(self.levels[target.tile])) > sk.max_lvl:
            return -1
        if sk.id == "actives.pale_ghost_touch":
            return target.tile if actor.main is None else -1
        if sk.id != "actives.pale_nether_step":
            return target.tile
        if actor.pale.nether_round == self.round or actor.is_rooted or actor.main is None or not actor.main.is_melee:
            return -1
        if distance == 1:
            return actor.tile
        candidates = [t for t in self.neighbors[target.tile] if t >= 0 and self.occ_actor[t] < 0 and not self.static_blocked[t]
                      and abs(int(self.levels[t]) - int(self.levels[target.tile])) <= 3]
        return min(candidates, key=lambda t: self.tile_dist(actor.tile, t), default=-1)

    def execute_ghost_skill(self, actor: ActorState, sk: SkillState, target: Optional[ActorState]) -> bool:
        if not actor.alive or actor.is_stunned:
            return False
        destination = self.ghost_skill_target(actor, sk, target)
        ap, fat = self.effective_skill_cost(actor, sk)
        if destination < 0 or actor.ap < ap or (actor.uses_fatigue() and actor.fat + fat > actor.fat_max):
            return False
        actor.ap -= ap
        if actor.uses_fatigue():
            actor.fat += fat
        actor.used_skill_this_turn = True
        if sk.id == "actives.pale_nether_step":
            actor.pale.nether_round = self.round
            if destination != actor.tile:
                self.occ_actor[actor.tile] = -1
                self.occ_actor[destination] = actor.uid
                actor.tile = destination
                self.mark_pos_dirty()
                self.refresh_auras()
            self.execute_attack_hit(actor, target, sk, allow_diversion=False)
            if not target.alive:
                actor.pale.ward = max(1, actor.pale.ward)
            return True
        if sk.id == "actives.pale_ghost_touch":
            self.execute_attack_hit(actor, target, sk, allow_diversion=False)
            return True
        fearsome = "perk.fearsome" in actor.perks
        wailing = 5 if "trait.pale_ghost_wailing" in actor.effects else 0
        bravery = actor.effective_bravery()
        grief = "effects.pale_grief_echo" in actor.effects
        with self._unmasked_ground_truth():
            if sk.id == "actives.pale_banshee_wail":
                actor.pale.banshee_used = True
                extra = max(0, int((bravery - 15) * 0.15)) if fearsome else 0
                for enemy in self.actors:
                    if not enemy.alive or enemy.side == actor.side or enemy.morale == MORALE_IGNORE or enemy.morale <= MORALE_FLEEING:
                        continue
                    distance = self.tile_dist(actor.tile, enemy.tile)
                    if distance <= 4 and self.check_morale(enemy, -1, -(max(5, 25 - 5 * distance) + extra + wailing)):
                        enemy.pale.malaise = True
                        if grief:
                            self._apply_direct_spell_hp(actor, enemy, 12)
            else:
                extra = max(0, int((bravery - 15) * 0.20)) if fearsome else max(0, int((bravery - 100) * 0.15))
                for _ in range(2):
                    if not target.alive:
                        break
                    if self.check_morale(target, -1, -(extra + wailing)):
                        target.pale.shaken_stacks += 1
                        if grief:
                            self._apply_direct_spell_hp(actor, target, 12)
            self._spread_ghost_grief(actor)
        return True

    def can_target_weaken(self, caster: ActorState, target: ActorState, skill: SkillState) -> bool:
        return (caster.alive and target.alive and target.side != caster.side
                and caster.weaken_cast_round != self.round
                and skill.min_r <= self.tile_dist(caster.tile, target.tile) <= skill.max_r)

    def _resolve_weaken(self, caster: ActorState, target: ActorState, skill: SkillState) -> bool:
        if not self.can_target_weaken(caster, target, skill):
            return False
        caster.weaken_cast_round = self.round
        if self.trace_actions and self.round <= 4:
            self.record_trace(caster, "skill", skill.id, target.tile)
        damage = self.rng.randint(12, 20)
        will = caster.will if caster.will > 0 else max(0, caster.brav - 20)
        duration = 2 + int("perk.bgp_necro_grandmaster" in caster.perks)
        self._apply_direct_spell_hp(caster, target, damage)
        if target.alive:
            target.weaken_turns, target.weaken_amt = duration, 2 + will // 20
            for other in self.actors:
                other.prey_turns = duration if other.uid == target.uid else 0
        if skill.scourge:
            for tile in self.neighbors[target.tile]:
                if tile < 0 or self.occ_actor[tile] < 0:
                    continue
                other = self.actors[self.occ_actor[tile]]
                if other.side == caster.side or not other.alive:
                    continue
                self._apply_direct_spell_hp(caster, other, damage // 2)
                if other.alive:
                    other.weaken_turns, other.weaken_amt = duration, 2 + will // 20
        self.trigger_grandmaster_pulse(caster)
        self.mark_aura_dirty()
        self.refresh_auras()
        return True

    def _apply_direct_spell_hp(self, caster: ActorState, target: ActorState, dmg: int):
        if not target.alive or dmg <= 0:
            return
        pre_hp = target.hp
        actual = min(pre_hp, dmg)
        target.hp -= actual
        self._try_ghost_reform(target)
        actual = max(0, pre_hp - target.hp)
        if target.hp <= 0 and "perk.pale_ud_unlife" in target.perks and not target.unlife_spent:
            target.unlife_spent = True
            target.hp = max(1, int(round(target.hp_max * 0.30)))
            actual = max(0, pre_hp - target.hp)
        elif target.hp <= 0 and "perk.nine_lives" in target.perks and not target.nine_lives_spent:
            target.nine_lives_spent = True
            target.nine_lives_active = True
            target.hp = self.rng.randint(11, 15)
            target.bleed_stacks.clear()
            actual = pre_hp - target.hp
        if caster.side != target.side and actual > 0:
            if caster.side == 0:
                self.stats["p_dmg"] += actual
                self.stats["p_hp_dmg"] += actual
                u_stat = self.stats["unit_dmg"].setdefault(caster.uid, [0, 0, 0])
                u_stat[0] += actual
            else:
                self.stats["e_dmg"] += actual
                self.stats["e_hp_dmg"] += actual
        if target.hp <= 0:
            self._on_actor_killed(caster, target)

    def _apply_direct_pierce_thorns(self, owner: ActorState, attacker: ActorState, dmg: int):
        if not owner.alive or not attacker.alive or dmg <= 0:
            return
        eff_dmg = max(1, int(round(dmg * attacker.nimble_mult * attacker.recv_tot * attacker.recv_reg)))
        self._apply_direct_spell_hp(owner, attacker, eff_dmg)

    def cast_corpse_shot(self, actor: ActorState, sk: SkillState, target_tile: int) -> bool:
        with self._unmasked_ground_truth():
            self._mark_bush_reveal(actor)
            if self.corpse_pool <= 0 or target_tile < 0 or target_tile >= self.n_tiles:
                return False
            oid = self.occ_actor[target_tile]
            if oid < 0 or not self.actors[oid].alive or self.actors[oid].side == actor.side:
                return False
            self.corpse_pool -= 1
            self.corpse_shots_used += 1
            if actor.side == 0:
                self.stats["p_cshot"] += 1
            target = self.actors[oid]
            self.execute_attack_hit(actor, target, sk, allow_diversion=True)
            self.place_corpse_shot_at(target_tile)
            self.refresh_auras()
            return True

    def cast_curse_of_ages(self, caster: ActorState, sk: SkillState, center_tile: int) -> bool:
        with self._unmasked_ground_truth():
            self._mark_bush_reveal(caster)
            return self._cast_curse_of_ages_impl(caster, sk, center_tile)

    def _cast_curse_of_ages_impl(self, caster: ActorState, sk: SkillState, center_tile: int) -> bool:
        if center_tile < 0 or center_tile >= self.n_tiles:
            return False
        w = max(0, caster.will if caster.will > 0 else caster.brav - 20)
        dur = 3 + (1 if "perk.bgp_necro_grandmaster" in caster.perks else 0)
        self.last_curse_round = self.round
        if caster.side == 0:
            self.stats["p_curse"] += 1
        self.trigger_grandmaster_pulse(caster)
        area = [center_tile]
        for d in range(6):
            nb = self.neighbors[center_tile, d]
            if nb >= 0:
                area.append(nb)
        for t in area:
            oid = self.occ_actor[t]
            if oid >= 0:
                e = self.actors[oid]
                if e.alive and e.side != caster.side:
                    e.curse_turns = dur
                    e.curse_will = w
        self.mark_aura_dirty()
        self.refresh_auras()
        return True

    def cast_corpse_explosion(self, caster: ActorState, sk: SkillState, corpse_tile: int) -> bool:
        with self._unmasked_ground_truth():
            self._mark_bush_reveal(caster)
            return self._cast_corpse_explosion_impl(caster, sk, corpse_tile)

    def _cast_corpse_explosion_impl(self, caster: ActorState, sk: SkillState, corpse_tile: int) -> bool:
        if not self.has_usable_corpse(corpse_tile, allow_guard=False):
            return False
        c_hp = max(60, int(self.corpse_max_hp[corpse_tile]))
        c_arm = max(0, int(self.corpse_armor[corpse_tile]))
        self.consume_corpse_at(corpse_tile)

        w = max(0, caster.will if caster.will > 0 else caster.brav - 20)
        dur_bonus = 1 if "perk.bgp_necro_grandmaster" in caster.perks else 0
        if caster.side == 0:
            self.stats["p_ce"] += 1
        self.trigger_grandmaster_pulse(caster)

        blunt_base = float(math.floor(c_hp * (0.20 + w / 400.0)))
        cut_base = float(math.floor(c_arm * 0.25))

        area = [corpse_tile]
        for d in range(6):
            nb = self.neighbors[corpse_tile, d]
            if nb >= 0:
                area.append(nb)

        for t in area:
            oid = self.occ_actor[t]
            if oid < 0:
                continue
            e = self.actors[oid]
            if not e.alive or e.side == caster.side:
                continue

            doom_mult = 1.25 if e.has_doom_aura else 1.0
            recv_mult = e.recv_tot * (0.50 if "effects.indomitable" in e.effects else 1.0)
            curse_applied = False

            for base_dmg, arm_m in ((blunt_base, 1.0), (cut_base, 1.5)):
                if not e.alive or base_dmg <= 0.0:
                    continue
                is_head = self.rng.randint(1, 100) <= 25
                part_pre = e.head_armor if is_head else e.body_armor
                curse_decay = 0
                if not curse_applied and e.curse_turns > 0 and part_pre > 0:
                    curse_applied = True
                    decay = 10 + (e.curse_will // 4)
                    curse_decay = self._damage_part_armor(e, is_head, decay)

                tot_arm = e.body_armor + e.head_armor
                bf_mult = max(0.38, 1.0 - 0.0005 * tot_arm) if "perk.battle_forged" in e.perks else 1.0
                cur_arm = e.head_armor if is_head else e.body_armor
                raw_d = base_dmg * doom_mult
                a_in = raw_d * arm_m * e.recv_arm * recv_mult * bf_mult
                if cur_arm <= 0:
                    hit_arm = 0
                else:
                    hit_arm = self._damage_part_armor(e, is_head, int(round(a_in)))
                arm_tot = curse_decay + hit_arm

                r_in = raw_d * e.recv_reg * recv_mult
                h_mult = 1.5 if (is_head and "perk.steel_brow" not in e.perks) else 1.0
                overflow = max(0.0, r_in - hit_arm) if a_in > cur_arm else 0.0
                hp_loss_raw = max(0, int(round(overflow * h_mult * e.nimble_mult)))

                pre_hp = e.hp
                actual_hp = min(pre_hp, hp_loss_raw)
                e.hp -= actual_hp
                if e.hp <= 0 and "perk.nine_lives" in e.perks and not e.nine_lives_spent:
                    e.nine_lives_spent = True
                    e.nine_lives_active = True
                    e.hp = self.rng.randint(11, 15)
                    e.bleed_stacks.clear()
                    actual_hp = pre_hp - e.hp

                tot_d = actual_hp + arm_tot
                if caster.side == 0:
                    self.stats["p_dmg"] += tot_d
                    self.stats["p_hp_dmg"] += actual_hp
                    self.stats["p_arm_dmg"] += arm_tot
                    u_stat = self.stats["unit_dmg"].setdefault(caster.uid, [0, 0, 0])
                    u_stat[0] += actual_hp
                    u_stat[1] += arm_tot

                if e.hp <= 0:
                    self._on_actor_killed(caster, e)
                    break

            if e.alive:
                e.stagger_turns = max(e.stagger_turns, 1 + dur_bonus)
                self.check_morale(e, -1, -float(w // 5))

        self.refresh_auras()
        return True

    def cast_flesh_reforge(self, caster: ActorState, sk: SkillState, target_unit: ActorState, corpse_tile: int) -> bool:
        with self._unmasked_ground_truth():
            return self._cast_flesh_reforge_impl(caster, sk, target_unit, corpse_tile)

    def _cast_flesh_reforge_impl(self, caster: ActorState, sk: SkillState, target_unit: ActorState, corpse_tile: int) -> bool:
        if not target_unit.alive or not self.has_usable_corpse(corpse_tile, allow_guard=False):
            return False
        has_bone = "effects.bgp_graft_bone" in target_unit.effects
        has_tendon = target_unit.graft_tendon or "effects.bgp_graft_tendon" in target_unit.effects
        if has_bone and has_tendon:
            return False
        self.consume_corpse_at(corpse_tile)
        if caster.side == 0:
            self.stats["p_reforge"] += 1
        self.trigger_grandmaster_pulse(caster)
        w = max(0, caster.will if caster.will > 0 else caster.brav - 20)
        if not has_bone:
            target_unit.effects.add("effects.bgp_graft_bone")
            target_unit.graft_bone_pool = 40 + (w // 2)
            target_unit.graft_bone_thorns = 5 + (w // 4)
        else:
            target_unit.effects.add("effects.bgp_graft_tendon")
            target_unit.graft_tendon = True
            target_unit.ap_max += 2
            if not target_unit.is_turn_done:
                target_unit.ap += 2
            target_unit.head_chance = min(100, target_unit.head_chance + 15)
        self.refresh_auras()
        return True

    def find_fling_back_dest(self, unhold_tile: int, target_tile: int) -> int:
        """Exact BB + Reforged `fling_back_skill.nut`: fling behind the UNHOLD (straight back, then +/-1 flank rear, `|dest.lvl - unhold.lvl| <= 1`)."""
        if unhold_tile < 0 or target_tile < 0:
            return -1
        if abs(int(self.levels[target_tile]) - int(self.levels[unhold_tile])) > 1:
            return -1
        d_ut = -1
        for d in range(6):
            if int(self.neighbors[unhold_tile, d]) == target_tile:
                d_ut = d
                break
        if d_ut < 0:
            return -1
        d_back = (d_ut + 3) % 6
        for cd in (d_back, (d_back + 1) % 6, (d_back + 5) % 6):
            dest = int(self.neighbors[unhold_tile, cd])
            if (
                dest >= 0
                and self.occ_actor[dest] < 0
                and self.static_blocked[dest] == 0
                and abs(int(self.levels[dest]) - int(self.levels[unhold_tile])) <= 1
            ):
                return dest
        return -1

    def execute_fling_back(self, actor: ActorState, blk: ActorState, fl_sk: Optional[SkillState] = None) -> bool:
        """Exact BB + Reforged `fling_back_skill.nut`: throw target behind Unhold, Unhold steps into target tile ignoring ZoC, +10 Fat, 10 base (+ drop) dmg."""
        if not actor.alive or not blk.alive or actor.is_rooted:
            return False
        if blk.imm_kb or blk.is_rooted or "effects.indomitable" in blk.effects:
            return False
        u_tile = actor.tile
        t_tile = blk.tile
        dest_b = self.find_fling_back_dest(u_tile, t_tile)
        if dest_b < 0:
            return False
        lvl_diff = abs(int(self.levels[dest_b]) - int(self.levels[t_tile]))
        # Move target behind Unhold & Unhold follows into target's vacated tile ignoring ZoC
        self.occ_actor[u_tile] = -1
        self.occ_actor[t_tile] = actor.uid
        self.occ_actor[dest_b] = blk.uid
        blk.tile = dest_b
        actor.tile = t_tile
        actor.tiles_moved_this_turn += 1
        actor.effects.discard("effects.shieldwall")
        actor.effects.discard("effects.spearwall")
        actor.effects.discard("effects.riposte")
        blk.effects.discard("effects.shieldwall")
        blk.effects.discard("effects.spearwall")
        blk.effects.discard("effects.riposte")
        if blk.uses_fatigue():
            blk.fat = min(blk.fat_max, blk.fat + 10)
        self.mark_pos_dirty()
        # Exact vanilla `fling_back_skill.nut:143` + `config/character.nut:80`: `10 + 10 * max(0, |dest_lvl - src_lvl| - 1)`
        base_fall = 10 + max(0, lvl_diff - 1) * 10
        eff_fall = max(1, int(math.floor(base_fall * blk.recv_tot * (0.85 if ("effects.pale_unyielding" in blk.effects and blk.hp_pct < 0.5) else 1.0))))
        self._apply_direct_spell_hp(actor, blk, eff_fall)
        self.refresh_auras()
        self.refresh_public_observations()
        return True

    def cast_pale_soul_chain(self, caster: ActorState, sk: SkillState, target: ActorState) -> bool:
        """Exact `pale_soul_chain.nut` + `souls.nut:206-218`: Champion marks collectible soulSpecies enemy <= markThreshold% HP within 6 tiles (1/battle)."""
        if self.soul_chain_marked_uid >= 0 or not caster.alive or not target.alive or target.side == caster.side:
            return False
        if self.tile_dist(caster.tile, target.tile) > max(6, sk.max_r):
            return False
        if not is_soul_species_cls(target.cls):
            return False
        thr_pct = int(getattr(self, "soul_mark_threshold", 50))
        if target.hp * 100 > target.hp_max * thr_pct:
            return False
        self.soul_chain_marked_uid = target.uid
        target.effects.add("effects.pale_bound_soul")
        if target.morale == MORALE_FLEEING:
            target.morale = MORALE_BREAKING
            self.update_zoc_flag(target)
        self.refresh_auras()
        return True

    def cast_pale_soul_bind(self, caster: ActorState, sk: SkillState, corpse_tile: int) -> bool:
        """Exact `pale_soul_bind.nut` + `soulbound.nut:196`: Scourge Chief 1/battle raises elite undead SoulboundClasses corpse within range 99 at 100% HP/armor."""
        if self.soul_bind_used or not caster.alive or not self.has_usable_corpse(corpse_tile, allow_guard=False):
            return False
        if self.tile_dist(caster.tile, corpse_tile) > max(99, sk.max_r):
            return False
        if self.occ_actor[corpse_tile] >= 0 or self.static_blocked[corpse_tile] != 0:
            return False
        dead_uid = int(self.corpse_actor[corpse_tile])
        dead_a = self.actors[dead_uid] if 0 <= dead_uid < len(self.actors) else None
        if dead_a is None or "undead" not in dead_a.flags or not is_soulbound_cls(dead_a.cls):
            return False
        self.consume_corpse_at(corpse_tile)
        self.soul_bind_used = True
        tmpl_k = "skeleton" if "skeleton" in dead_a.flags else "zombie"
        rev = self.spawn_unit_from_template(tmpl_k, corpse_tile, is_raised_corpse=False, source_dead=dead_a, side_override=caster.side, is_pale_shot=True)
        if rev is not None:
            rev.hp_max = max(rev.hp_max, dead_a.hp_max)
            rev.hp = rev.hp_max
            rev.flags.add("PaleSoulbound")
            self.refresh_auras()
            return True
        return False

    def move_actor_along_path(self, actor: ActorState, dest_tile: int, ap_cost: int, fat_cost: int, steps: int, ignore_zoc_aoo: bool = False) -> bool:
        with self._unmasked_ground_truth():
            if actor.alive and dest_tile != actor.tile and self.occ_actor[dest_tile] >= 0:
                # Bush-ambush discovery: if destination tile was occupied by a bush-hidden enemy, stop on closest adjacent empty tile & reveal!
                amb_uid = int(self.occ_actor[dest_tile])
                amb = self.actors[amb_uid]
                if amb.alive and amb.side != actor.side and self.hides_entity[dest_tile] != 0:
                    amb.revealed_in_bush_round = self.round
                    self.mark_vis_dirty()
                    stop_t = -1
                    best_d = 999
                    for d_nb in range(6):
                        nb = int(self.neighbors[dest_tile, d_nb])
                        if nb >= 0 and self.occ_actor[nb] < 0 and self.static_blocked[nb] == 0:
                            dd = self.tile_dist(actor.tile, nb)
                            if dd < best_d and abs(int(self.levels[nb]) - int(self.levels[dest_tile])) <= 1:
                                best_d = dd
                                stop_t = nb
                    if stop_t >= 0 and stop_t != actor.tile:
                        frac = max(1, best_d) / float(max(1, steps))
                        return self._move_actor_along_path_impl(
                            actor, stop_t, max(2, int(round(ap_cost * frac))), int(round(fat_cost * frac)), max(1, best_d), ignore_zoc_aoo=ignore_zoc_aoo
                        )
                    actor.ap = max(0, actor.ap - 2)
                    self.refresh_public_observations()
                    return False
            res_mv = self._move_actor_along_path_impl(actor, dest_tile, ap_cost, fat_cost, steps, ignore_zoc_aoo=ignore_zoc_aoo)
            self.refresh_public_observations()
            return res_mv

    def _move_actor_along_path_impl(self, actor: ActorState, dest_tile: int, ap_cost: int, fat_cost: int, steps: int, ignore_zoc_aoo: bool = False) -> bool:
        """Move `actor` to `dest_tile`, triggering ZoC Attacks of Opportunity and Spearwall checks."""
        if not actor.alive or dest_tile == actor.tile or self.occ_actor[dest_tile] >= 0:
            return False

        # Putrid Fly Swarm: +4 Fatigue on starting movement / footwork while adjacent to hostile undead swarm
        if actor.fly_swarm_adj > 0 and "undead" not in actor.flags:
            actor.fat = min(actor.fat_max, actor.fat + 4)

        start_tile = actor.tile
        # If leaving an enemy ZoC without Footwork/Passing Step, trigger free AoOs!
        if not ignore_zoc_aoo and not actor.ignores_movement_zoc:
            s_lvl = self.levels[start_tile]
            for d in range(6):
                nb = self.neighbors[start_tile, d]
                if nb < 0 or abs(self.levels[nb] - s_lvl) > 1:
                    continue
                oid = self.occ_actor[nb]
                if oid >= 0:
                    foe = self.actors[oid]
                    if foe.alive and foe.side != actor.side and foe.has_zoc():
                        aoo_sk = self._select_aoo_skill(foe)
                        if aoo_sk is not None:
                            self.execute_attack_hit(foe, actor, aoo_sk, allow_diversion=False, is_free_aoo=True)
                            if not actor.alive:
                                return False

        # Check enemy Spearwall at dest_tile!
        d_lvl = self.levels[dest_tile]
        for d in range(6):
            nb = self.neighbors[dest_tile, d]
            if nb < 0 or abs(self.levels[nb] - d_lvl) > 1:
                continue
            oid = self.occ_actor[nb]
            if oid >= 0:
                foe = self.actors[oid]
                if foe.alive and foe.side != actor.side and "effects.spearwall" in foe.effects and self.tile_dist(start_tile, nb) > 1:
                    sp_sk = self._select_aoo_skill(foe)
                    if sp_sk is not None:
                        hit = self.execute_attack_hit(foe, actor, sp_sk, allow_diversion=False, is_free_aoo=True)
                        if not actor.alive:
                            return False
                        if hit:
                            # Repelled back onto previous tile; spend partial AP/Fat and stop!
                            actor.ap = max(0, actor.ap - max(2, ap_cost))
                            actor.fat = min(actor.fat_max, actor.fat + fat_cost)
                            return False

        # Commit move
        if self.trace_actions and self.round <= 4:
            self.record_trace(actor, "move", "move", dest_tile)
        self.occ_actor[start_tile] = -1
        self.occ_actor[dest_tile] = actor.uid
        actor.tile = dest_tile
        self.mark_pos_dirty()
        vt = getattr(actor, "_turn_visited_tiles", None)
        if vt is not None:
            vt.add(dest_tile)
        actor.ap = max(0, actor.ap - ap_cost)
        actor.fat = min(actor.fat_max, actor.fat + (fat_cost if actor.uses_fatigue() else 0))
        actor.tiles_moved_this_turn += steps
        actor.steady_brace_active = False
        actor.passing_step_ready = False
        actor.entrenched_stacks = 0
        actor.double_strike_ready = False
        # Reforged `perk.rf_ghostlike`: moving next to a surrounded enemy primes +20% direct & 1.25x total dmg
        if "perk.rf_ghostlike" in actor.perks:
            for d_gh in range(6):
                nb_gh = self.neighbors[dest_tile, d_gh]
                if nb_gh >= 0 and self.occ_actor[nb_gh] >= 0:
                    foe_gh = self.actors[self.occ_actor[nb_gh]]
                    if foe_gh.alive and foe_gh.side != actor.side and self.zoc_count_at(nb_gh, foe_gh.side) >= 2:
                        actor.ghostlike_ready = True
                        break
        # Moving cancels active Shieldwall / Spearwall
        actor.effects.discard("effects.shieldwall")
        actor.effects.discard("effects.spearwall")
        self.check_and_mark_company_contact()

        # Vanilla surrounded morale check when an attacker steps adjacent to an enemy already engaged by >= 1 ally!
        for d in range(6):
            nb = self.neighbors[dest_tile, d]
            if nb >= 0 and self.occ_actor[nb] >= 0:
                foe = self.actors[self.occ_actor[nb]]
                if foe.alive and foe.side != actor.side and "undead" not in foe.flags and self.tile_dist(start_tile, nb) > 1:
                    surr_n = self.zoc_count_at(nb, foe.side)
                    if surr_n >= 2:
                        self.check_morale(foe, -1, -3.0 * (surr_n - 1))

        # Reforged Opportunist & Vanquisher tile triggers
        c_uid = self.corpse_actor[dest_tile]
        if "perk.rf_opportunist" in actor.perks and c_uid >= 0 and self.actors[c_uid].side != actor.side and self.corpse_used[dest_tile] == 0:
            self.corpse_used[dest_tile] = 1
            self._sync_corpse_index_tile(dest_tile)
            actor.opportunist_primed = True
        if "perk.rf_vanquisher" in actor.perks and not actor.vanquisher_spent and dest_tile in actor.vanquisher_tiles:
            actor.vanquisher_active = True

        self.refresh_auras()
        return True

    def get_aoe_tiles(self, origin_tile: int, aim_tile: int, sk_id: str) -> List[int]:
        """Compute exact hex arc/line/circle affected tiles for melee AoE skills."""
        if sk_id in ("actives.thresh", "actives.round_swing", "actives.tail_slam_big"):
            out = []
            for d in range(6):
                nb = self.neighbors[origin_tile, d]
                if nb >= 0 and abs(self.levels[nb] - self.levels[origin_tile]) <= 1:
                    out.append(nb)
            return out

        # Find direction from origin_tile toward aim_tile
        aim_dir = -1
        for d in range(6):
            if self.neighbors[origin_tile, d] == aim_tile:
                aim_dir = d
                break

        if sk_id in ("actives.split", "actives.rf_cleaving_split", "actives.split_axe", "actives.ghost_split", "actives.ignite_firelance"):
            out = [aim_tile]
            if aim_dir >= 0:
                behind = self.neighbors[aim_tile, aim_dir]
                if behind >= 0 and abs(self.levels[behind] - self.levels[origin_tile]) <= 1:
                    out.append(behind)
            return out

        if sk_id in ("actives.swing", "actives.shatter", "actives.rf_cleaving_swing", "actives.sweep"):
            if aim_dir < 0:
                return [aim_tile]
            out = []
            for d in (aim_dir, (aim_dir + 5) % 6, (aim_dir + 4) % 6):
                nb = self.neighbors[origin_tile, d]
                if nb >= 0 and abs(self.levels[nb] - self.levels[origin_tile]) <= 1:
                    out.append(nb)
            return out

        if sk_id in ("actives.reap", "actives.censer_castigate"):
            # 3-tile arc at distance 1-2 around aim_tile
            out = [aim_tile]
            for d in range(6):
                nb = self.neighbors[aim_tile, d]
                if nb >= 0 and nb != origin_tile and self.tile_dist(origin_tile, nb) == 2 and abs(self.levels[nb] - self.levels[origin_tile]) <= 1:
                    out.append(nb)
                    if len(out) >= 3:
                        break
            return out

        if sk_id == "actives.fire_handgonne":
            # Exact BB `fire_handgonne_skill.nut` 6-tile cone (`aim_tile` + forward + left/right fan)
            fwd = aim_dir
            if fwd < 0:
                best_d_step = 999
                for d in range(6):
                    nb0 = self.neighbors[origin_tile, d]
                    if nb0 >= 0:
                        dd = self.tile_dist(nb0, aim_tile)
                        if dd < best_d_step:
                            best_d_step = dd
                            fwd = d
            if fwd < 0:
                return [aim_tile]
            left_d = (fwd + 5) % 6
            right_d = (fwd + 1) % 6
            out = [aim_tile]
            nb_fwd = self.neighbors[aim_tile, fwd]
            if nb_fwd >= 0 and nb_fwd != origin_tile:
                out.append(nb_fwd)
            for side_d in (left_d, right_d):
                nb_side = self.neighbors[aim_tile, side_d]
                if nb_side >= 0 and nb_side != origin_tile:
                    if nb_side not in out:
                        out.append(nb_side)
                    nb_side_fwd = self.neighbors[nb_side, fwd]
                    if nb_side_fwd >= 0 and nb_side_fwd != origin_tile and nb_side_fwd not in out:
                        out.append(nb_side_fwd)
            return out

        return [aim_tile]

    def spawn_unit_from_template(
        self,
        tmpl_key: str,
        tile_idx: int,
        is_raised_corpse: bool = False,
        source_dead: Optional[ActorState] = None,
        side_override: int = 0,
        is_pale_shot: bool = False,
    ) -> Optional[ActorState]:
        with self._unmasked_ground_truth():
            return self._spawn_unit_from_template_impl(
                tmpl_key, tile_idx, is_raised_corpse=is_raised_corpse, source_dead=source_dead, side_override=side_override, is_pale_shot=is_pale_shot
            )

    def _spawn_unit_from_template_impl(
        self,
        tmpl_key: str,
        tile_idx: int,
        is_raised_corpse: bool = False,
        source_dead: Optional[ActorState] = None,
        side_override: int = 0,
        is_pale_shot: bool = False,
    ) -> Optional[ActorState]:
        if tile_idx < 0 or self.occ_actor[tile_idx] >= 0 or self.static_blocked[tile_idx] == 1:
            return None
        t_dict = self.templates.get(tmpl_key)
        if not self.trace_actions and not is_raised_corpse and tmpl_key in ("zombie", "skeleton"):
            pool = self.templates.get(f"{tmpl_key}_pool")
            if isinstance(pool, list) and len(pool) > 0:
                t_dict = pool[self.rng.randint(0, len(pool) - 1)]
        if t_dict is None and not is_raised_corpse:
            # Fallback summon template when no captured template is available.
            is_hound = tmpl_key in ("warhound", "dreadwolf")
            is_skel = tmpl_key == "skeleton"
            is_lich = tmpl_key == "lich"
            hp = 260 if is_lich else (95 if tmpl_key == "dreadwolf" else (65 if is_hound else (75 if is_skel else (source_dead.hp_max if source_dead is not None else 95))))
            b_arm = 240 if is_lich else (85 if is_hound else (110 if is_skel else 75))
            h_arm = 240 if is_lich else (0 if is_hound else (110 if is_skel else 65))
            act = ActorState(
                uid=len(self.actors),
                orig_id=9000 + len(self.actors),
                slot=-1,
                faction=2,
                side=0,
                name="尸妖王" if is_lich else ("恐狼" if tmpl_key == "dreadwolf" else ("战犬" if is_hound else ("骷髅卫士" if is_skel else "复活行尸"))),
                cls="pale_lich" if is_lich else ("direwolf" if tmpl_key == "dreadwolf" else ("warhound" if is_hound else ("skeleton_medium" if is_skel else "zombie_yeoman"))),
                tile=tile_idx,
                xp=350 if is_lich else 120,
                morale=MORALE_CONFIDENT if is_hound else MORALE_IGNORE,
                max_morale=MORALE_CONFIDENT if is_hound else MORALE_IGNORE,
                hp=hp,
                hp_max=hp,
                ap=12 if is_hound else (7 if tmpl_key == "zombie" else 9),
                ap_max=12 if is_hound else (7 if tmpl_key == "zombie" else 9),
                fat=0,
                fat_max=100,
                fat_rec=18 if is_hound else 15,
                vision=7,
                ideal_range=1,
                ap_costs=np.full(16, 2, dtype=np.int32),
                fat_costs=np.full(16, 2 if is_hound else 0, dtype=np.int32),
                lvl_ap=1,
                lvl_fat=0,
                max_trav_lvl=1,
                flags=set() if is_hound else ({"undead", "skeleton"} if is_skel else {"undead"}),
                will=0,
                nimble_mult=0.65 if tmpl_key == "dreadwolf" else 1.0,
                base_msk=88 if is_lich else (72 if tmpl_key == "dreadwolf" else (60 if is_hound else (66 if is_skel else 58))),
                base_rsk=0,
                base_mdef=25 if is_lich else (20 if is_hound else (20 if is_skel else 5)),
                base_rdef=20 if is_skel else 10,
                base_brav=75 if is_hound else 100,
                base_init=125 if is_hound else (95 if is_lich else (70 if is_skel else 40)),
                msk=88 if is_lich else (72 if tmpl_key == "dreadwolf" else (60 if is_hound else (66 if is_skel else 58))),
                rsk=0,
                mdef=25 if is_lich else (20 if is_hound else (20 if is_skel else 5)),
                rdef=20 if is_skel else 10,
                brav=75 if is_hound else 100,
                dmg_min=75 if is_lich else (40 if tmpl_key == "dreadwolf" else (25 if is_hound else 35)),
                dmg_max=95 if is_lich else (60 if tmpl_key == "dreadwolf" else (40 if is_hound else 50)),
                dmg_reg_mult=1.0,
                dmg_arm_mult=1.2 if is_lich else 1.0,
                dmg_tot_mult=1.0,
                melee_mult=1.0,
                ranged_mult=1.0,
                dir_mult=1.0,
                dir_add=0.0,
                dir_melee_add=0.0,
                dir_ranged_add=0.0,
                head_chance=25,
                head_mult=1.5,
                fat_dealt_mult=1.0,
                reach=6 if is_lich else 4,
                off_ri=0,
                def_ri=2 if is_skel else 0,
                bonus_ra=0,
                aff_reach=True,
                surr_bonus=5.0,
                surr_def=0.0,
                recv_tot=1.0,
                recv_reg=1.0,
                recv_arm=1.0,
                recv_melee=1.0,
                recv_ranged=1.0,
                reroll_def=0,
                imm_stun=is_lich,
                imm_root=False,
                imm_kb=is_lich,
                imm_disarm=is_lich,
                imm_bleed=True,
                imm_daze=False,
                aff_dying=False,
                aff_fleeing=False,
                tgt_attr=1.0,
                spec_shield=is_skel,
                main=ItemState(
                    id="weapon.cleaver", script="", name="Weapon", slot=0, blocked_slot=-1,
                    is_melee=True, is_ranged=False, is_2h=is_lich, is_shield=False, is_tool=False,
                    is_throw=False, is_bow=False, is_xbow=False, is_firearm=False,
                    wep_types={"Cleaver"} if is_lich else {"Sword"},
                    cond=100, cond_max=100, stam_mod=0,
                    dmg_min=75 if is_lich else 35, dmg_max=95 if is_lich else 50,
                    arm_mult=1.2, dir_mult=0.30, head_chance=0, acc_add=0, shield_dmg=0,
                    mdef=0, rdef=0, r_min=1, r_max=1, ammo=0, ammo_max=0, ammo_type=-1,
                    is_loaded=True, reach=6 if is_lich else 4, val=500,
                ),
                off=ItemState(
                    id="shield.ancient", script="", name="TowerShield", slot=1, blocked_slot=-1,
                    is_melee=False, is_ranged=False, is_2h=False, is_shield=True, is_tool=False,
                    is_throw=False, is_bow=False, is_xbow=False, is_firearm=False,
                    wep_types=set(), cond=60, cond_max=60, stam_mod=0,
                    dmg_min=0, dmg_max=0, arm_mult=1.0, dir_mult=0.0, head_chance=0, acc_add=0, shield_dmg=0,
                    mdef=20, rdef=20, r_min=0, r_max=0, ammo=0, ammo_max=0, ammo_type=-1,
                    is_loaded=True, reach=0, val=200,
                ) if is_skel else None,
                body=ItemState(
                    id="armor.undead", script="", name="Armor", slot=2, blocked_slot=-1,
                    is_melee=False, is_ranged=False, is_2h=False, is_shield=False, is_tool=False,
                    is_throw=False, is_bow=False, is_xbow=False, is_firearm=False,
                    wep_types=set(), cond=b_arm, cond_max=b_arm, stam_mod=0,
                    dmg_min=0, dmg_max=0, arm_mult=1.0, dir_mult=0.0, head_chance=0, acc_add=0, shield_dmg=0,
                    mdef=0, rdef=0, r_min=0, r_max=0, ammo=0, ammo_max=0, ammo_type=-1,
                    is_loaded=True, reach=0, val=200,
                ),
                head=ItemState(
                    id="helm.undead", script="", name="Helm", slot=3, blocked_slot=-1,
                    is_melee=False, is_ranged=False, is_2h=False, is_shield=False, is_tool=False,
                    is_throw=False, is_bow=False, is_xbow=False, is_firearm=False,
                    wep_types=set(), cond=h_arm, cond_max=h_arm, stam_mod=0,
                    dmg_min=0, dmg_max=0, arm_mult=1.0, dir_mult=0.0, head_chance=0, acc_add=0, shield_dmg=0,
                    mdef=0, rdef=0, r_min=0, r_max=0, ammo=0, ammo_max=0, ammo_type=-1,
                    is_loaded=True, reach=0, val=200,
                ),
                ammo=None,
                acc=None,
                bag=[],
                perks={"perk.battle_forged", "perk.berserk", "perk.killing_frenzy"} if is_lich else ({"perk.shield_expert", "perk.rotation"} if is_skel else set()),
                effects=set(),
                skills={
                    "actives.cleave": SkillState(
                        id="actives.cleave", cls="cleave", ap=4, fat=0, min_r=1, max_r=1, max_lvl=1,
                        is_atk=True, is_ranged=False, is_aoe=False, is_wep=True, is_targeted=True,
                        dir_mult=0.30, hit_bonus=0, hit_per_tile=0, shield_rel=True, sw_rel=True, spw_rel=True,
                        ign_rip=False, free_uses_left=0, scourge=False,
                    )
                },
                agent_cls="zombie_agent",
                is_summon=not is_lich,
                is_lich=is_lich,
                is_promoted_lich=is_lich,
            )
            if is_skel:
                act.skills["actives.shieldwall"] = SkillState(
                    id="actives.shieldwall", cls="shieldwall", ap=4, fat=0, min_r=0, max_r=0, max_lvl=0,
                    is_atk=False, is_ranged=False, is_aoe=False, is_wep=False, is_targeted=False,
                    dir_mult=0.0, hit_bonus=0, hit_per_tile=0, shield_rel=True, sw_rel=True, spw_rel=False,
                    ign_rip=False, free_uses_left=0, scourge=False,
                )
        elif is_raised_corpse:
            # Authentic `BGP.Necro.raise` / `onResurrect`:
            # - `PaleShot` corpse (`is_pale_shot=True`): 100/100 HP unarmed Zombie (`zombie_bite`), 0 equipped armor (receives Flesh of Iron temp armor!).
            # - BGP ordinary corpse: floor(45% HP) and pre-death remaining armor.
            # - Enemy Necromancer (`side_override == 1`): Vanilla `raise_undead` (`85%` HP, full remaining gear).
            r_base_ha = 0
            r_base_ham = 0
            r_base_ba = 0
            r_base_bam = 0
            if is_pale_shot:
                hp_r = 100
                r_main = None
                r_off = None
                r_body = None
                r_head = None
            else:
                hp_r = (
                    max(1, source_dead.hp_max if source_dead is not None else 85)
                    if side_override == 0
                    else max(55, int((source_dead.hp_max if source_dead is not None else 80) * 0.85))
                )
                r_main = copy.deepcopy(source_dead.main) if (source_dead is not None and source_dead.main is not None and source_dead.main.is_melee) else ItemState(
                    id="weapon.hand_axe", script="", name="Weapon", slot=0, blocked_slot=-1,
                    is_melee=True, is_ranged=False, is_2h=False, is_shield=False, is_tool=False,
                    is_throw=False, is_bow=False, is_xbow=False, is_firearm=False,
                    wep_types={"Axe"}, cond=60, cond_max=60, stam_mod=0,
                    dmg_min=30, dmg_max=45, arm_mult=1.1, dir_mult=0.25, head_chance=0, acc_add=0, shield_dmg=0,
                    mdef=0, rdef=0, r_min=1, r_max=1, ammo=0, ammo_max=0, ammo_type=-1, is_loaded=True, reach=4, val=150,
                )
                r_off = copy.deepcopy(source_dead.off) if (source_dead is not None and source_dead.off is not None and source_dead.off.is_shield and source_dead.off.cond > 0) else None
                r_body = copy.deepcopy(source_dead.body) if (source_dead is not None and source_dead.body is not None) else None
                r_head = copy.deepcopy(source_dead.head) if (source_dead is not None and source_dead.head is not None) else None
                if source_dead is not None:
                    r_base_bam = source_dead.base_body_arm_max
                    r_base_ba = max(0, source_dead.base_body_arm)
                    r_base_ham = source_dead.base_head_arm_max
                    r_base_ha = max(0, source_dead.base_head_arm)
            act = ActorState(
                uid=len(self.actors),
                orig_id=9000 + len(self.actors),
                slot=-1,
                faction=2,
                side=0,
                name="复活行尸",
                cls="zombie",
                tile=tile_idx,
                xp=90,
                morale=MORALE_IGNORE,
                max_morale=MORALE_IGNORE,
                hp=hp_r,
                hp_max=hp_r,
                ap=6 if is_pale_shot else 7,
                ap_max=6 if is_pale_shot else 7,
                fat=0,
                fat_max=100,
                fat_rec=15,
                vision=7,
                ideal_range=r_main.r_max if r_main is not None else 1,
                ap_costs=np.full(16, 2, dtype=np.int32),
                fat_costs=np.full(16, 0, dtype=np.int32),
                lvl_ap=1,
                lvl_fat=0,
                max_trav_lvl=1,
                flags={"undead", "PaleRaised"},
                will=0,
                nimble_mult=1.0,
                base_msk=50 if is_pale_shot else 52,
                base_rsk=0,
                base_mdef=5,
                base_rdef=5,
                base_brav=60,
                base_init=35,
                msk=50 if is_pale_shot else 52,
                rsk=0,
                mdef=5 + (r_off.mdef if r_off is not None else 0),
                rdef=5 + (r_off.rdef if r_off is not None else 0),
                brav=60,
                dmg_min=r_main.dmg_min if r_main is not None else 30,
                dmg_max=r_main.dmg_max if r_main is not None else 45,
                dmg_reg_mult=1.0,
                dmg_arm_mult=r_main.arm_mult if r_main is not None else 0.70,
                dmg_tot_mult=1.0,
                melee_mult=1.0,
                ranged_mult=1.0,
                dir_mult=1.0,
                dir_add=0.0,
                dir_melee_add=0.0,
                dir_ranged_add=0.0,
                head_chance=25,
                head_mult=1.5,
                fat_dealt_mult=1.0,
                reach=r_main.reach if (r_main is not None and r_main.reach > 0) else (2 if is_pale_shot else 4),
                off_ri=0,
                def_ri=0,
                bonus_ra=0,
                aff_reach=True,
                surr_bonus=5.0,
                surr_def=0.0,
                recv_tot=1.0,
                recv_reg=1.0,
                recv_arm=1.0,
                recv_melee=1.0,
                recv_ranged=1.0,
                reroll_def=0,
                imm_stun=False,
                imm_root=False,
                imm_kb=False,
                imm_disarm=False,
                imm_bleed=True,
                imm_daze=False,
                aff_dying=False,
                aff_fleeing=False,
                tgt_attr=1.0,
                spec_shield=False,
                main=r_main,
                off=r_off,
                body=r_body,
                head=r_head,
                ammo=None,
                acc=None,
                bag=[],
                perks={"perk.backstabber"},
                effects=set(),
                skills={},
                agent_cls="zombie_agent",
                is_summon=True,
                is_lich=False,
                base_head_arm=r_base_ha,
                base_head_arm_max=r_base_ham,
                base_body_arm=r_base_ba,
                base_body_arm_max=r_base_bam,
            )
            self._rebuild_weapon_skills(act)
            if r_main is None:
                act.dmg_min, act.dmg_max = 30, 45
                act.skills["actives.zombie_bite"] = SkillState(
                    "actives.zombie_bite", "zombie_bite", 4, 0, 1, 1, 1,
                    True, False, False, False, True, 0.30, 0, 0, True, True, True, False, 0, False
                )
        else:
            d_copy = copy.deepcopy(t_dict)
            act = self._build_actor(d_copy, len(self.actors))
            act.tile = tile_idx
            act.side = 0
            act.faction = 2
            act.is_lich = tmpl_key == "lich"
            act.is_promoted_lich = act.is_lich and (
                "effects.pale_barrow_dread" in act.effects
                or "bgp_eternal_guard" in act.flags
                or "effects.pale_dead_command" in act.effects
                or act.cls == "pale_lich"
            )
            act.is_pet = tmpl_key in ("warhound", "dreadwolf")
            act.is_summon = not act.is_lich

        if side_override == 1:
            act.side = 1
            act.faction = 3
            act.is_lich = False
            act.is_promoted_lich = False
            act.is_pet = False
            act.is_summon = True
            act.is_formation_summon = False
        elif tmpl_key in ("warhound", "dreadwolf"):
            act.is_pet = True
            act.is_summon = True
            act.is_formation_summon = False
            self.stats["p_pet_rel"] += 1
        else:
            act.flags.add("bgp_necro_minion")
            if tmpl_key in ("zombie", "skeleton") and not is_raised_corpse:
                act.is_formation_summon = True
                act.flags.add("PaleFormationSummon")
            chief = next((c for c in self.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
            if chief is not None:
                # Undying Champion +10% base stats (only apply on fallback when template didn't already bake it in!) & Eternal Guard flag
                if act.is_lich and "perk.bgp_necro_undying_champion" in chief.perks:
                    act.flags.add("bgp_eternal_guard")
                    if t_dict is None:
                        act.hp_max = int(round(act.hp_max * 1.10))
                        act.hp = act.hp_max
                        act.msk = int(round(act.msk * 1.10))
                        act.mdef = int(round(act.mdef * 1.10))
                        act.rdef = int(round(act.rdef * 1.10))
                        act.brav = int(round(act.brav * 1.10))
                        act.base_init = int(round(act.base_init * 1.10))
                        act.reach += 1
                # Blood Sucking (`perk.bgp_necro_blood_sucking` -> `racial.vampire`)
                if "perk.bgp_necro_blood_sucking" in chief.perks:
                    act.perks.add("racial.vampire")
                # Mind Meld (`perk.bgp_necro_mind_meld`): copies defensive/passive perks (including Nimble, Underdog, Steel Brow, Survival Instinct!)
                if "perk.bgp_necro_mind_meld" in chief.perks:
                    had_nimble = "perk.nimble" in act.perks
                    had_colossus = "perk.colossus" in act.perks
                    for mp in (
                        "perk.colossus",
                        "perk.steel_brow",
                        "perk.nimble",
                        "perk.rf_poise",
                        "perk.hold_out",
                        "perk.underdog",
                        "perk.dodge",
                        "perk.anticipation",
                        "perk.nine_lives",
                        "perk.stalwart",
                        "perk.rf_survival_instinct",
                    ):
                        if mp in chief.perks:
                            act.perks.add(mp)
                    if "perk.colossus" in act.perks and not had_colossus and is_raised_corpse:
                        act.hp_max = int(round(act.hp_max * 1.25))
                        act.hp = act.hp_max
                    if "perk.nimble" in act.perks and (not had_nimble or act.nimble_mult >= 0.99):
                        arm_fat = 0
                        if act.body is not None and act.body.cond > 0:
                            arm_fat += abs(act.body.stam_mod)
                        if act.head is not None and act.head.cond > 0:
                            arm_fat += abs(act.head.stam_mod)
                        act.nimble_mult = 0.40 if arm_fat <= 15 else min(1.0, 0.40 + ((arm_fat - 15) ** 1.23) * 0.01)
                # Zombie Fearsome & Bravery = caster Bravery // 2
                if tmpl_key == "zombie" or is_raised_corpse:
                    act.perks.discard("perk.overwhelm")
                    act.perks.add("perk.fearsome")
                    act.brav = max(1, chief.brav // 2)
                # Scourge Flesh of Iron temporary armor bonus (`20 + floor(W/4)`, skip if template already applied it!)
                self.apply_flesh_of_iron(chief, act, skip_if_present=(t_dict is not None and not is_raised_corpse))
                self.trigger_grandmaster_pulse(chief)

        if is_raised_corpse and (side_override == 0 or is_pale_shot):
            act.hp = act.hp_max if is_pale_shot else max(1, act.hp_max * 45 // 100)

        act.orig_side = act.side ^ getattr(self, "_active_persp_side", 0)
        self.actors.append(act)
        if "perk.rf_long_reach" in act.perks:
            self._long_reach_uids.append(act.uid)
        self.occ_actor[tile_idx] = act.uid
        self._sync_actor_arrays()
        if act.is_lich:
            self.lich_deployed = True
            self.lich_uid = act.uid
            if act.is_promoted_lich:
                chief_chk = next((c for c in self.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
                if chief_chk is not None:
                    chief_chk.imm_kb = True
        self.mark_pos_dirty()
        self.refresh_auras()
        self.refresh_public_observations()
        self.check_and_mark_company_contact()
        # Newly spawned units enter the current round turn queue at the end (matching BB TurnSequenceBar.addEntity)
        self.turn_queue.append(act.uid)
        return act

    def swap_bag_weapon(self, actor: ActorState, bag_idx: int) -> bool:
        with self._unmasked_ground_truth():
            return self._swap_bag_weapon_impl(actor, bag_idx)

    def _swap_bag_weapon_impl(self, actor: ActorState, bag_idx: int) -> bool:
        if bag_idx < 0 or bag_idx >= len(actor.bag):
            return False
        new_it = actor.bag[bag_idx]
        old_main = actor.main
        has_qh = ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks)
        need_drop_off = new_it.is_2h and actor.off is not None
        # Reforged 0.9.3 `perk_quick_hands.nut`: 1 free swap per turn (`IsSpent`), never Shields, never 2H melee <-> 2H melee
        is_both_2h_melee = (
            old_main is not None
            and old_main.is_melee
            and old_main.is_2h
            and new_it.is_melee
            and new_it.is_2h
        )
        free_qh = has_qh and not actor.quick_hands_spent and not new_it.is_shield and not need_drop_off and not is_both_2h_melee
        swap_ap = 0 if free_qh else 4
        if actor.ap < swap_ap:
            return False

        actor.bag.pop(bag_idx)
        if new_it.is_shield or new_it.is_tool:
            if actor.off is not None:
                actor.bag.append(actor.off)
            if old_main is not None and old_main.is_2h:
                actor.bag.append(old_main)
                actor.main = None
            actor.off = new_it
        else:
            if old_main is not None:
                actor.bag.append(old_main)
            if need_drop_off and actor.off is not None:
                actor.bag.append(actor.off)
                actor.off = None
            actor.main = new_it

        actor.ap -= swap_ap
        if free_qh:
            actor.quick_hands_spent = True
        actor.hit_enemies_reach.clear()
        self._rebuild_weapon_skills(actor)
        self.update_zoc_flag(actor)
        self.mark_pos_dirty()
        return True

    def stow_offhand_to_bag(self, actor: ActorState) -> bool:
        """Stow an equipped offhand throwing net into backpack via 0-AP Quick Hands to unlock Double Grip."""
        with self._unmasked_ground_truth():
            if actor.off is None or actor.off.is_shield or "throwing_net" not in actor.off.id.lower():
                return False
            has_qh = "perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks
            if not has_qh or actor.quick_hands_spent:
                return False
            max_bag = 4 if "perk.bags_and_belts" in actor.perks else 2
            if len(actor.bag) >= max_bag:
                return False
            actor.bag.append(actor.off)
            actor.off = None
            actor.quick_hands_spent = True
            self._rebuild_weapon_skills(actor)
            self.update_zoc_flag(actor)
            self.mark_pos_dirty()
            return True

    def execute_juggernaut_charge(
        self, actor: ActorState, dest_tile: int, tgt_actor: Optional[ActorState] = None
    ) -> bool:
        """Execute Reforged `actives.rf_swordmaster_charge`: 1..2-tile leap -> Indomitable + adjacent Stagger + 1.5x melee strike."""
        if (
            not actor.alive
            or dest_tile < 0
            or dest_tile >= self.n_tiles
            or self.occ_actor[dest_tile] >= 0
            or self.static_blocked[dest_tile] != 0
            or actor.is_rooted
            or self.zoc_count_at(actor.tile, actor.side) > 0
        ):
            return False
        sk_chg = actor.skills.get("actives.rf_swordmaster_charge")
        has_jug = sk_chg is not None or (
            ("perk.rf_swordmaster_juggernaut" in actor.perks or "perk.bgp_iron_juggernaut" in actor.perks)
            and actor.main is not None
            and actor.main.is_2h
            and "Sword" in getattr(actor.main, "wep_types", ())
        )
        d_jc = self.tile_dist(actor.tile, dest_tile)
        ap_c = sk_chg.ap if sk_chg is not None else 5
        fat_c = sk_chg.fat if sk_chg is not None else 25
        if (
            not has_jug
            or not (1 <= d_jc <= 2)
            or actor.ap < ap_c
            or (actor.uses_fatigue() and actor.fat + fat_c > actor.fat_max)
            or abs(int(self.levels[actor.tile]) - int(self.levels[dest_tile])) > 1
        ):
            return False
        adj_foes = [
            self.actors[int(self.occ_actor[nb])]
            for nb in self.neighbors[dest_tile]
            if nb >= 0
            and self.occ_actor[nb] >= 0
            and self.actors[int(self.occ_actor[nb])].alive
            and self.actors[int(self.occ_actor[nb])].side != actor.side
            and abs(int(self.levels[nb]) - int(self.levels[dest_tile])) <= 1
        ]
        if not adj_foes:
            return False
        if self.trace_actions and self.round <= 4:
            self.record_trace(actor, "skill", "actives.rf_swordmaster_charge", dest_tile)
        actor.ap -= ap_c
        if actor.uses_fatigue():
            actor.fat = min(actor.fat_max, actor.fat + fat_c)
        actor.used_skill_this_turn = True
        actor.effects.discard("effects.shieldwall")
        actor.effects.discard("effects.spearwall")
        actor.effects.discard("effects.riposte")
        actor.effects.discard("effects.rf_covered_by_ally")
        actor.covered_by_ally_uid = -1
        actor.effects.add("effects.indomitable")
        self.occ_actor[actor.tile] = -1
        actor.tile = dest_tile
        self.occ_actor[dest_tile] = actor.uid
        actor.tiles_moved_this_turn += d_jc
        self.mark_pos_dirty()
        self.refresh_auras()
        for ef in adj_foes:
            ef.effects.add("effects.staggered")
            ef.stagger_turns = max(int(getattr(ef, "stagger_turns", 0)), 2)
        strike_tgt = tgt_actor if (tgt_actor is not None and tgt_actor in adj_foes) else adj_foes[0]
        pri_sk = next((s for s in actor.skills.values() if s.is_atk and not s.is_aoe and not s.is_ranged and s.is_wep), None)
        if pri_sk is not None and actor.alive and strike_tgt.alive:
            old_dm = pri_sk.dmg_mult
            pri_sk.dmg_mult = old_dm * 1.5
            try:
                self.execute_attack_hit(actor, strike_tgt, pri_sk, allow_diversion=False, is_free_aoo=True)
            finally:
                pri_sk.dmg_mult = old_dm
        return True

    def _rebuild_weapon_skills(self, actor: ActorState):
        # Remove previous weapon skills & shieldwall/throw_net, then add skills matching equipped main/off!
        keep = {k: v for k, v in actor.skills.items() if not v.is_wep and k not in ("actives.shieldwall", "actives.knock_back", "actives.throw_net", "actives.reload_bolt", "actives.reload_handgonne")}
        actor.skills = keep

        w = actor.main
        if w is not None:
            actor.dmg_min = w.dmg_min
            actor.dmg_max = w.dmg_max
            actor.ideal_range = w.r_max if w.is_melee else 1
            w_r = w.reach if w.reach > 0 else (7 if w.r_max >= 2 else (6 if w.is_2h else 4))
            actor.reach = (actor.base_body_reach + w_r) if w.is_melee else actor.base_body_reach
            if w.is_bow:
                actor.skills["actives.quick_shot"] = SkillState("actives.quick_shot", "quick_shot", 4, 15, 1, w.r_max, 4, True, True, False, True, True, w.dir_mult, 0, -4, True, True, False, False, 0, False)
                actor.skills["actives.aimed_shot"] = SkillState("actives.aimed_shot", "aimed_shot", 7, 20, 1, w.r_max, 4, True, True, False, True, True, w.dir_mult + 0.05, 10, -2, True, True, False, False, 0, False)
            elif w.is_xbow:
                actor.skills["actives.shoot_bolt"] = SkillState("actives.shoot_bolt", "shoot_bolt", 3, 5, 1, w.r_max, 4, True, True, False, True, True, w.dir_mult, w.acc_add + 15, -3, True, True, False, False, 0, False)
                actor.skills["actives.reload_bolt"] = SkillState("actives.reload_bolt", "reload_bolt", 4, 15, 0, 0, 0, False, False, False, False, False, 0.0, 0, 0, False, False, False, False, 0, False)
            elif w.is_throw:
                sid = "actives.throw_axe" if "Axe" in w.wep_types else "actives.throw_javelin"
                th_base = 15
                th_mult = 0.75 if "perk.mastery.throwing" in actor.perks else 1.0
                th_fat = int(math.ceil(round(th_base * th_mult, 1)))
                actor.skills[sid] = SkillState(sid, "throw", 4, th_fat, 2, 4, 4, True, True, False, True, True, w.dir_mult + (0.25 if "perk.duelist" in actor.perks else 0.0), 20, -15, True, True, False, False, 0, False, -1, th_base, th_mult, 0)
            elif w.is_melee:
                ap_atk = 6 if w.is_2h else 4
                if w.r_max >= 2 and "perk.mastery.polearm" in actor.perks:
                    ap_atk = 5
                fat_base = 15 if w.is_2h else (7 if w.id in ("weapon.arming_sword", "weapon.noble_sword", "weapon.named_sword") else 10)
                has_w_mast = (
                    ("Sword" in w.wep_types and "perk.mastery.sword" in actor.perks)
                    or ("Cleaver" in w.wep_types and "perk.mastery.cleaver" in actor.perks)
                    or ("Axe" in w.wep_types and "perk.mastery.axe" in actor.perks)
                    or ("Hammer" in w.wep_types and "perk.mastery.hammer" in actor.perks)
                    or ("Mace" in w.wep_types and "perk.mastery.mace" in actor.perks)
                    or ("Spear" in w.wep_types and "perk.mastery.spear" in actor.perks)
                    or ("Flail" in w.wep_types and "perk.mastery.flail" in actor.perks)
                    or ("Dagger" in w.wep_types and "perk.mastery.dagger" in actor.perks)
                    or (w.r_max >= 2 and "perk.mastery.polearm" in actor.perks)
                )
                fat_mult_w = 0.75 if has_w_mast else 1.0
                fat_atk = int(math.ceil(round(fat_base * fat_mult_w, 1)))
                d_pen = w.dir_mult + (0.25 if (not w.is_2h and actor.off is None and "perk.duelist" in actor.perks) else 0.0)
                hit_b = 20 if "Spear" in w.wep_types else (5 if "Sword" in w.wep_types else 0)
                min_r = 2 if (w.r_max >= 2 and w.r_min >= 2) else 1
                actor.skills["actives.slash"] = SkillState("actives.slash", "slash", ap_atk, fat_atk, min_r, w.r_max, 1, True, False, False, True, True, d_pen, hit_b, 0, "Flail" not in w.wep_types, True, True, False, 0, False, -1, fat_base, fat_mult_w, 0)
                if "Dagger" in w.wep_types:
                    actor.skills["actives.puncture"] = SkillState("actives.puncture", "puncture", 4, 20, 1, 1, 1, True, False, False, True, True, 1.0, -15, 0, True, True, True, False, 0, False)
                if "Cleaver" in w.wep_types:
                    if "whip" in w.id.lower() or "whip" in w.script.lower():
                        cl_m = "perk.mastery.cleaver" in actor.perks
                        dis_fat = 15 if cl_m else 20
                        actor.skills["actives.whip"] = SkillState("actives.whip", "whip", 4, 10 if cl_m else 13, 1, 3, 2, True, False, False, True, True, 0.10, 0, 0, True, True, False, True, 0, False)
                        actor.skills["actives.disarm"] = SkillState("actives.disarm", "disarm", 5, dis_fat, 1, 3, 2, True, False, False, True, True, 0.0, -10 if cl_m else -20, 0, True, True, False, True, 0, False)
                    else:
                        actor.skills["actives.decapitate"] = SkillState("actives.decapitate", "decapitate", ap_atk, 20, 1, 1, 1, True, False, False, True, True, d_pen, 0, 0, True, True, True, False, 0, False)
                if "Mace" in w.wep_types and not w.is_2h:
                    actor.skills["actives.knock_out"] = SkillState("actives.knock_out", "knock_out", 4, 25, 1, 1, 1, True, False, False, True, True, d_pen, 0, 0, True, True, True, False, 0, False)
                if "Hammer" in w.wep_types:
                    actor.skills["actives.crush_armor"] = SkillState("actives.crush_armor", "crush_armor", ap_atk, 25, 1, 1, 1, True, False, False, True, True, 0.0, 0, 0, True, True, True, False, 0, False)
        else:
            actor.dmg_min, actor.dmg_max = 10, 15
            actor.ideal_range = 1
            actor.reach = 2

        if actor.off is not None:
            if actor.off.is_shield and actor.off.cond > 0:
                actor.skills["actives.shieldwall"] = SkillState("actives.shieldwall", "shieldwall", 4, 20, 0, 0, 0, False, False, False, False, False, 0.0, 0, 0, False, False, False, False, 0, False)
            elif actor.off.id in ("tool.throwing_net", "tool.reinforced_throwing_net"):
                actor.skills["actives.throw_net"] = SkillState("actives.throw_net", "throw_net", 5, 15, 1, 2, 2, False, True, False, False, True, 0.0, 100, 0, False, False, False, False, 0, False)

    def is_battle_over(self) -> Tuple[bool, int]:
        """Return `(ended, winner_side)`: `0` = Player win, `1` = Player loss, `2` = Simultaneous wipe draw, `-1` = ongoing."""
        p_active = 0
        p_alive_bros = 0
        p_alive = 0
        e_active = 0
        e_alive_bros = 0
        e_alive = 0
        p_has_chief = False
        e_has_chief = False
        for a in self.actors[: self.init_actor_count]:
            if a.is_non_combatant:
                continue
            if "isChief" in a.flags:
                if a.side == 0:
                    p_has_chief = True
                else:
                    e_has_chief = True
        for a in self.actors:
            if not a.alive or a.is_non_combatant:
                continue
            if a.side == 0:
                p_alive += 1
                if not a.is_summon and not a.is_lich:
                    p_alive_bros += 1
                if a.morale != MORALE_FLEEING:
                    p_active += 1
            else:
                e_alive += 1
                if not a.is_summon and not a.is_lich:
                    e_alive_bros += 1
                if a.morale != MORALE_FLEEING:
                    e_active += 1
        # Account for fog-masked hidden living enemies without mutating/toggling fog mask state
        if self._fog_mask_depth > 0 and self._fog_unmask_suspend == 0 and self._fog_masked_records:
            for e, _, _ in self._fog_masked_records:
                if e.hp > 0 and not e.is_non_combatant:
                    e_alive += 1
                    if not e.is_summon and not e.is_lich:
                        e_alive_bros += 1
                    if e.morale != MORALE_FLEEING:
                        e_active += 1

        p_out = (p_alive_bros == 0 or p_active == 0) if p_has_chief else (p_alive == 0 or p_active == 0)
        e_out = (e_alive_bros == 0 or e_active == 0) if e_has_chief else (e_alive == 0 or e_active == 0)
        if p_out and e_out:
            return True, 2
        if p_out:
            return True, 1
        if e_out:
            return True, 0
        return False, -1

    def start_new_round(self):
        self.round += 1
        for actor in self.actors:
            if self.round == 6:
                actor.wight_order = False
                actor.effects.discard("effects.pale_wight_order")
            actor.pale.shaken_stacks = 0
            actor.effects.discard("effects.pale_wail_shaken")
        for t in range(self.n_tiles):
            if self.hazard_turns[t] > 0:
                self.hazard_turns[t] -= 1

        # Process scheduled Vanilla/Reforged zombie self-resurrections (`Wiedergänger` 66%, `zombie_knight` 60%, `rf_zombie_hero` 90%)
        if self.pending_self_res:
            still_pending = []
            for entry in self.pending_self_res:
                due_r, r_tile, dead_uid, dead_cls, dead_side, dead_fac, was_decap = entry
                if due_r > self.round:
                    still_pending.append(entry)
                    continue
                if (
                    0 <= r_tile < self.n_tiles
                    and self.corpse_actor[r_tile] == dead_uid
                    and self.corpse_used[r_tile] == 0
                    and self.occ_actor[r_tile] < 0
                    and self.static_blocked[r_tile] == 0
                    and 0 <= dead_uid < len(self.actors)
                ):
                    orig = self.actors[dead_uid]
                    self.consume_corpse_at(r_tile)
                    orig.alive = True
                    orig.has_self_resurrected = True
                    orig.tile = r_tile
                    # Exact vanilla `config/character.nut:147` (`Corpse.Hitpoints = 0.45`)
                    orig.hp = max(1, int(math.floor(orig.hp_max * 0.45)))
                    orig.is_turn_done = False
                    orig.turn_started = False
                    orig.wait_spent = False
                    if was_decap and orig.cls == "rf_zombie_hero":
                        orig.head = None
                        orig.base_head_arm = 0
                    self.occ_actor[r_tile] = orig.uid
                    self.update_zoc_flag(orig)
                    self.mark_pos_dirty()
            self.pending_self_res = still_pending

        self.mark_pos_dirty()
        self.refresh_auras()
        self.refresh_public_observations()
        order = []
        for a in self.actors:
            if not a.alive:
                continue
            a.is_turn_done = False
            a.turn_started = False
            a.wait_spent = False
            a.overwhelm_stacks = 0
            a.command_buff = False
            order.append(a)

        # Sort descending by BB + Reforged TurnOrderInitiative (`InitiativeAfterWaitMult = 0.75` from LAST round's Wait unless Relentless; Armored Unhold +40 on R1-R2!)
        order.sort(
            key=lambda u: (
                (
                    u.effective_initiative()
                    + (40.0 if (self.round <= 2 and "unhold" in u.cls and ("armored" in u.cls or u.body_armor_max >= 200)) else 0.0)
                ) * (0.75 if (u.waited_last_round and "perk.relentless" not in u.perks) else 1.0)
                + (5000.0 if "effects.rf_covered_by_ally" in u.effects else 0.0),
                self.rng.random(),
            ),
            reverse=True,
        )
        for u in order:
            u.waited_last_round = False
        self.turn_queue = [u.uid for u in order]

    def _try_auto_revive_guard(self, chief: ActorState):
        if (
            self.pending_guard_revive_tile < 0
            or self.round <= self.pending_guard_death_round
            or "perk.bgp_necro_undying_champion" not in chief.perks
        ):
            return
        ct = self.pending_guard_revive_tile
        if self.corpse_is_guard[ct] == 0:
            self.pending_guard_revive_tile = -1
            return

        spawn_t = -1
        if self.occ_actor[ct] < 0 and self.static_blocked[ct] == 0:
            spawn_t = ct
        else:
            # Shove occupying enemy or pick adjacent empty tile
            occ_id = self.occ_actor[ct]
            if occ_id >= 0 and self.actors[occ_id].side != chief.side and not self.actors[occ_id].imm_kb:
                foe = self.actors[occ_id]
                for d in range(6):
                    nb = self.neighbors[ct, d]
                    if nb >= 0 and self.occ_actor[nb] < 0 and self.static_blocked[nb] == 0 and abs(self.levels[nb] - self.levels[ct]) <= 1:
                        self.occ_actor[ct] = -1
                        self.occ_actor[nb] = foe.uid
                        foe.tile = nb
                        self.mark_pos_dirty()
                        foe.effects.discard("effects.shieldwall")
                        foe.effects.discard("effects.spearwall")
                        foe.effects.discard("effects.riposte")
                        spawn_t = ct
                        break
            if spawn_t < 0:
                for center in (ct, chief.tile):
                    for d in range(6):
                        nb = self.neighbors[center, d]
                        if nb >= 0 and self.occ_actor[nb] < 0 and self.static_blocked[nb] == 0:
                            spawn_t = nb
                            break
                    if spawn_t >= 0:
                        break
        if spawn_t < 0:
            return

        self.consume_corpse_at(ct)
        self.pending_guard_revive_tile = -1
        rev = self.spawn_unit_from_template("lich", spawn_t)
        if rev is not None:
            w = max(0, chief.will if chief.will > 0 else chief.brav - 20)
            pct = min(0.50, 0.15 + w / 500.0)
            rev.hp = max(1, int(math.floor(rev.hp_max * pct)))
            if rev.body is not None and rev.body.cond_max > 0:
                rev.body.cond = max(1, int(math.floor(rev.body.cond_max * pct)))
            if rev.head is not None and rev.head.cond_max > 0:
                rev.head.cond = max(1, int(math.floor(rev.head.cond_max * pct)))

    def on_actor_turn_start(self, a: ActorState) -> bool:
        """Apply start-of-turn recovery, status ticks, bleed, stun, and fleeing movement.

        Returns `True` if actor can act this turn, `False` if stunned/dead/fleeing-handled.
        """
        if not a.alive:
            return False

        # Clear stances that expire on actor's next turn start (respecting Reforged `perk.rf_shield_sergeant` adjacent Shieldwall retention!)
        if "effects.shieldwall" in a.effects:
            keep_sw = False
            if a.has_shield and "actives.shieldwall" in a.skills:
                self_sgt = "perk.rf_shield_sergeant" in a.perks
                a_lvl = int(self.levels[a.tile])
                for d_sw in range(6):
                    nb_sw = self.neighbors[a.tile, d_sw]
                    if nb_sw >= 0 and self.occ_actor[nb_sw] >= 0 and abs(int(self.levels[nb_sw]) - a_lvl) <= 1:
                        ally_sw = self.actors[self.occ_actor[nb_sw]]
                        if ally_sw.alive and ally_sw.faction == a.faction and "actives.shieldwall" in ally_sw.skills:
                            if self_sgt or "perk.rf_shield_sergeant" in ally_sw.perks:
                                keep_sw = True
                                break
            if not keep_sw:
                a.effects.discard("effects.shieldwall")
        a.effects.discard("effects.spearwall")
        a.effects.discard("effects.riposte")
        a.effects.discard("effects.indomitable")
        a.effects.discard("effects.adrenaline")
        a.nine_lives_active = False
        a.reach_adv_stacks = 0
        a.hit_enemies_reach.clear()
        a.tiles_moved_this_turn = 0
        a._turn_visited_tiles = {a.tile}
        a.tempo_init = 0
        a.spear_mastery_spent = False
        a.berserk_spent_this_turn = False
        a.quick_hands_spent = False
        a.wolf_bite_used_this_turn = False
        a.passing_step_ready = False
        a.vanquisher_active = False
        a.vanquisher_spent = False
        a.soften_blows_used = False
        a.battle_flow_used = False
        a.double_strike_ready = False
        a.combo_ready = False
        a.ghostlike_ready = False
        a.used_skill_this_turn = False
        a.turn_started = True
        a.pale.chill_turns = max(0, a.pale.chill_turns - 1)
        if a.pale.followers & PALE_FOLLOWER_EMBALMER:
            a.hp = min(a.hp_max, a.hp + max(1, a.hp_max * 6 // 100))
        if "effects.pale_mist_ward" in a.effects and self.round - a.pale.mist_round >= 3:
            a.pale.mist_round = self.round
            a.pale.ward = max(1, a.pale.ward)
        if "perk.pale_ud_ethereal_veil" in a.perks:
            if not a.pale.ether_hit and self.round > 1:
                a.pale.ether_stacks = min(3, a.pale.ether_stacks + 1)
            a.pale.ether_hit = False
        if a.pale.malaise and self._test_morale(a):
            a.pale.malaise = False
        a.attacked_this_turn = False
        a.si_miss_stacks = 0
        a.from_all_sides_stacks = 0
        a.effects.discard("effects.rf_from_all_sides")
        a.inspiring_ap_bonus = 0
        a.sanguinary_uses_left = 2
        a.sanguinary_spent_attack = False
        a.whirling_death_stacks = 0
        a.bleed_added_this_turn = 0

        # Reforged `perk.rf_exude_confidence`: if holder morale >= Steady (and not Ignore), adjacent allies with lower morale gain +1 morale!
        if "perk.rf_exude_confidence" in a.perks and a.morale >= MORALE_STEADY and a.morale != MORALE_IGNORE:
            for d_ec in range(6):
                nb_ec = self.neighbors[a.tile, d_ec]
                if nb_ec >= 0 and self.occ_actor[nb_ec] >= 0:
                    al_ec = self.actors[self.occ_actor[nb_ec]]
                    if al_ec.alive and al_ec.side == a.side and al_ec.morale != MORALE_IGNORE and al_ec.morale < a.morale:
                        prev_m = al_ec.morale
                        al_ec.morale = min(MORALE_CONFIDENT, al_ec.morale + 1)
                        if prev_m == MORALE_FLEEING:
                            self.update_zoc_flag(al_ec)
                        if al_ec.morale == MORALE_CONFIDENT:
                            self.mark_aura_dirty()

        # Reforged `perk.rf_the_rush_of_battle`: carry over stacks gained since last turn
        if "perk.rf_the_rush_of_battle" in a.perks:
            a.rush_battle_stacks = min(5, a.rush_battle_new)
            a.rush_battle_new = 0

        # Reforged `perk.rf_entrenched`: +1 stack (max 5) on turn start if did not move
        if "perk.rf_entrenched" in a.perks and a.is_armed_ranged and a.tiles_moved_this_turn == 0 and self.round > 1:
            a.entrenched_stacks = min(5, a.entrenched_stacks + 1)

        # Reforged `perk.rf_battle_fervor`: +1 stack on Confident turn start (max 4), 0 if not Confident
        if "perk.rf_battle_fervor" in a.perks:
            if a.morale == MORALE_CONFIDENT:
                a.battle_fervor_stacks = min(4, a.battle_fervor_stacks + 1)
            else:
                a.battle_fervor_stacks = 0

        # Reforged `perk.inspiring_presence`: allies starting turn adjacent to inspirer while engaged get +3 AP
        if any(
            self.neighbors[a.tile, d] >= 0
            and self.occ_actor[self.neighbors[a.tile, d]] >= 0
            and self.actors[self.occ_actor[self.neighbors[a.tile, d]]].alive
            and self.actors[self.occ_actor[self.neighbors[a.tile, d]]].side == a.side
            and "perk.inspiring_presence" in self.actors[self.occ_actor[self.neighbors[a.tile, d]]].perks
            for d in range(6)
        ) and self.zoc_count_at(a.tile, a.side) > 0:
            a.inspiring_ap_bonus = 3

        # Reforged `perk.rf_shield_sergeant`: auto-grant / maintain free Shieldwall when adjacent to Shield Sergeant
        if a.has_shield and "actives.shieldwall" in a.skills and not a.is_stunned and a.morale != MORALE_FLEEING:
            sgt_adj = False
            a_has_sgt = "perk.rf_shield_sergeant" in a.perks
            for d in range(6):
                nb = self.neighbors[a.tile, d]
                if nb >= 0 and self.occ_actor[nb] >= 0 and abs(int(self.levels[nb]) - int(self.levels[a.tile])) <= 1:
                    oa = self.actors[self.occ_actor[nb]]
                    if oa.alive and oa.side == a.side and "actives.shieldwall" in oa.skills and (a_has_sgt or "perk.rf_shield_sergeant" in oa.perks):
                        sgt_adj = True
                        break
            if sgt_adj:
                a.effects.add("effects.shieldwall")

        # Champion Chief auto-revives fallen Lich King on Chief's next turn start!
        if "isChief" in a.flags and self.pending_guard_revive_tile >= 0:
            self._try_auto_revive_guard(a)

        # Scourge Undead Regeneration (`perk.bgp_necro_regeneration`): minion/Lich heals 5 + W//5 HP & +14 flat Head/Body armor (when paired with Flesh of Iron)
        if "bgp_necro_minion" in a.flags or a.is_lich:
            chief = next((c for c in self.actors if c.alive and "isChief" in c.flags and c.side == a.side), None)
            if chief is not None and "perk.bgp_necro_regeneration" in chief.perks:
                w = max(0, chief.will if chief.will > 0 else chief.brav - 20)
                a.hp = min(a.hp_max, a.hp + 5 + (w // 5))
                if "perk.bgp_necro_flesh_of_iron" in chief.perks:
                    self.restore_flat_armor(a, 14)

        # Permanent Undead `perk.pale_ud_regenerative` (`pale_ud_perk.nut`): heals max(1, floor(hp_max * 0.08)) at start of turn
        if "perk.pale_ud_regenerative" in a.perks and a.hp < a.hp_max:
            a.hp = min(a.hp_max, a.hp + max(1, int(math.floor(a.hp_max * 0.08))))

        # Reforged Unhold Regeneration (`unhold_racial.nut`): heals 15% Max HP & halves active bleed stacks at start of turn!
        if "racial.unhold" in a.effects or "unhold" in a.cls:
            if a.hp < a.hp_max:
                a.hp = min(a.hp_max, a.hp + max(1, int(math.floor(a.hp_max * 0.15))))
            if a.bleed_stacks:
                a.bleed_stacks = a.bleed_stacks[: len(a.bleed_stacks) // 2]

        # Permanent Undead `perk.pale_ud_rot_stench`: +5 Fatigue to adjacent living enemies on turn start
        if "perk.pale_ud_rot_stench" in a.perks:
            for d in range(6):
                nb = self.neighbors[a.tile, d]
                if nb >= 0 and self.occ_actor[nb] >= 0:
                    foe = self.actors[self.occ_actor[nb]]
                    if foe.alive and foe.side != a.side and "undead" not in foe.flags:
                        foe.fat = min(foe.fat_max, foe.fat + 5)

        # Lich King `pale_barrow_dread`: 2-tile mental morale check on turn start -> marks failed foes as Prey!
        if a.is_lich:
            for foe in self.actors:
                if foe.alive and foe.side != a.side and "undead" not in foe.flags and self.tile_dist(a.tile, foe.tile) <= 2:
                    if self.check_morale(foe, -1, -10.0):
                        for other in self.actors:
                            if other.uid != foe.uid and other.prey_turns > 0:
                                other.prey_turns = 0
                        foe.prey_turns = max(foe.prey_turns, 2)

        # Miasma hazard & Goblin poison + Bleed ticks
        if self.hazard_turns[a.tile] > 0 and "undead" not in a.flags:
            a.hp -= self.rng.randint(5, 10)
            if a.hp <= 0:
                self._on_actor_killed(None, a)
                return False
        if a.goblin_poison_turns > 0 and "undead" not in a.flags:
            a.hp -= 5
            if a.hp <= 0:
                self._on_actor_killed(None, a)
                return False

        # Bleed ticks (Reforged `perk.hold_out` halves bleed damage)
        if a.bleed_stacks:
            bleed_mult = 0.5 if "perk.hold_out" in a.perks else 1.0
            tot_bleed_dmg = int(math.floor(len(a.bleed_stacks) * 5.0 * bleed_mult))
            new_bleeds = [bt - 1 for bt in a.bleed_stacks if bt - 1 > 0]
            a.bleed_stacks = new_bleeds
            if tot_bleed_dmg > 0:
                a.hp -= tot_bleed_dmg
            if a.hp <= 0:
                self._on_actor_killed(None, a)
                return False

        # AP & Fatigue recovery (exact Vanilla `actor.nut:1217`: min(fat - fat_rec, fat_max - 15) + `perk.rf_bloodlust` + `effects.withered` + `rf_encumbrance`)
        a.ap = a.dynamic_ap_max()
        rec_f = float(a.fat_rec)
        if "perk.rf_bloodlust" in a.perks and a.bloodlust_stacks > 0:
            # `perk_rf_bloodlust.nut`: FatigueRecoveryRateMult = 1.0 + 0.15 * Stacks (exact float before floor!)
            rec_f = float(a.fat_rec) * (1.0 + 0.15 * a.bloodlust_stacks)
            a.bloodlust_stacks = max(0, a.bloodlust_stacks - 1)
        elif "effects.withered" in a.effects and a.wither_turns >= 2:
            # Vanilla `withered_effect`: Turn 1 (-10 -> 5) ticks onTurnStart to Turn 2 (-6 -> 9) before fatigue recovery
            rec_f = max(5.0, rec_f + 4.0)
        if a.uses_fatigue():
            a.fat = max(0, min(int(math.floor(float(a.fat) - rec_f)), a.fat_max - 15))
        else:
            a.fat = max(0, int(math.floor(float(a.fat) - rec_f)))
        enc_fat = a.encumbrance_turn_fat()
        if enc_fat > 0:
            a.fat = min(a.fat_max, a.fat + enc_fat)
        a.steady_brace_active = True
        a.sweeping_strikes_active = False
        a.sweeping_strikes_targets.clear()
        a.follow_up_procs = 0
        a.for_free_proc_mult = 1.0

        # Decrement start-of-turn timed buffs/debuffs
        if a.kf_turns > 0:
            a.kf_turns -= 1
        if a.daze_turns > 0:
            a.daze_turns -= 1
            if a.daze_turns <= 0:
                a.effects.discard("effects.dazed")
        if a.stagger_turns > 0:
            a.stagger_turns -= 1
            if a.stagger_turns <= 0:
                a.effects.discard("effects.staggered")
        if a.knee_arrow_turns > 0:
            a.knee_arrow_turns -= 1
            if a.knee_arrow_turns <= 0:
                a.effects.discard("effects.rf_arrow_to_the_knee")
        if a.rattled_turns > 0:
            a.rattled_turns -= 1
            if a.rattled_turns <= 0:
                a.effects.discard("effects.rf_rattled")
        if a.worn_down_turns > 0:
            a.worn_down_turns -= 1
            if a.worn_down_turns <= 0:
                a.effects.discard("effects.rf_worn_down")
        if a.undead_poison_turns > 0:
            a.undead_poison_turns -= 1
            if a.undead_poison_turns <= 0:
                a.effects.discard("effects.bgp_undead_poison")
        if a.hold_steady_turns > 0:
            a.hold_steady_turns -= 1
        if a.goblin_poison_turns > 0:
            a.goblin_poison_turns -= 1
            if a.goblin_poison_turns <= 0:
                a.effects.discard("effects.goblin_poison")
        if a.insect_swarm_turns > 0:
            a.insect_swarm_turns -= 1
            if a.insect_swarm_turns <= 0:
                a.effects.discard("effects.insect_swarm")

        if a.stun_turns > 0:
            a.stun_turns -= 1
            a.is_turn_done = True
            self.update_zoc_flag(a)
            return False

        if a.disarm_turns > 0:
            # Disarm lasts through this turn, cleared at turn end
            pass

        # Fleeing actors NEVER spontaneously self-rally in BB (only allied Sergeant Rally the Troops can rally them); they flee away from enemies (eating ZoC AoOs!)
        if a.morale == MORALE_FLEEING:
            self._execute_flee_step(a)
            a.is_turn_done = True
            return False

        return True

    def _execute_flee_step(self, a: ActorState):
        if a.is_rooted:
            return
        best_t = -1
        best_d = -1
        enemies = [e.tile for e in self.actors if e.alive and e.side != a.side]
        if not enemies:
            return
        cur_min = min(self.tile_dist(a.tile, et) for et in enemies)
        for d in range(6):
            nb = self.neighbors[a.tile, d]
            if nb < 0 or self.occ_actor[nb] >= 0 or self.static_blocked[nb] == 1:
                continue
            if abs(self.levels[nb] - self.levels[a.tile]) > a.max_trav_lvl:
                continue
            nm = min(self.tile_dist(nb, et) for et in enemies)
            if nm > cur_min and nm > best_d:
                best_d = nm
                best_t = nb
        if best_t >= 0:
            self.move_actor_along_path(a, best_t, 2, 4, 1, ignore_zoc_aoo=False)

    def can_use_recover(self, a: ActorState) -> bool:
        """Hard constraint for Reforged 0.9.3 `actives.recover`: legal iff not moved & no skill used (Wait allowed)."""
        if "actives.recover" not in a.skills or not a.uses_fatigue():
            return False
        if a.tiles_moved_this_turn > 0 or a.used_skill_this_turn or a.ap < min(9, a.ap_max):
            return False
        return True

    def execute_recover(self, a: ActorState) -> bool:
        """Exact Reforged `actives.recover`: usable only before moving/using any skill (Wait allowed); halves fatigue and ends turn."""
        if not self.can_use_recover(a):
            return False
        if self.trace_actions and self.round <= 4:
            self.record_trace(a, "skill", "actives.recover", a.tile)
        a.fat = a.fat // 2
        a.ap = 0
        a.used_skill_this_turn = True
        a.is_turn_done = True
        return True

    def wait_actor_turn(self, a: ActorState):
        """Execute BB + Reforged `entityWaitTurn` (FIFO end of CurrentEntities; 0.75x Initiative applies on NEXT round; resets Decisive/Tempo; triggers `perk.rf_second_wind` AP recovery)."""
        if a.wait_spent:
            a.is_turn_done = True
            return
        a.wait_spent = True
        a.waited_last_round = True
        a.decisive_stacks = 0
        a.tempo_init = 0
        a.double_strike_ready = False
        a.combo_ready = False
        a.ghostlike_ready = False
        a.hit_enemies_reach.clear()
        a.exploit_opponents.clear()
        # Reforged `perk_rf_second_wind.nut`: recover AP up to `min(4, max_ap)` on Wait!
        if "perk.rf_second_wind" in a.perks:
            target_ap = min(4, a.dynamic_ap_max())
            if a.ap < target_ap:
                a.ap = target_ap
        if a.side == 0:
            self.stats["p_waits"] += 1
        else:
            self.stats["e_waits"] += 1

        # Exact BB + Reforged `TurnSequenceBar.entityWaitTurn` FIFO placement: append to the end of `CurrentEntities`!
        self.turn_queue.append(a.uid)

    def on_actor_turn_end(self, actor: ActorState):
        """Canonical end-of-turn debuff/buff tick & aura refresh (shared by `run_battle` and CRN search rollouts)."""
        if not actor.alive or not actor.is_turn_done:
            return
        if actor.covered_by_ally_uid >= 0:
            actor.covered_by_ally_uid = -1
            actor.effects.discard("effects.rf_covered_by_ally")
        actor.pale.phase_turns = max(0, actor.pale.phase_turns - 1)
        actor.pale.numb_turns = max(0, actor.pale.numb_turns - 1)
        if actor.weaken_turns > 0:
            actor.weaken_turns -= 1
        if actor.prey_turns > 0:
            actor.prey_turns -= 1
        if "perk.rf_decisive" in actor.perks and not actor.wait_spent:
            actor.decisive_stacks = min(3, actor.decisive_stacks + 1)
        if "perk.rf_vigilant" in actor.perks:
            actor.vigilant_ap_bonus = actor.ap // 2
        else:
            actor.vigilant_ap_bonus = 0
        actor.effects.discard("effects.rf_take_aim")
        actor.overwhelm_stacks = 0
        actor.exploit_opponents.clear()
        if actor.distracted_turns > 0:
            actor.distracted_turns -= 1
            if actor.distracted_turns <= 0:
                actor.effects.discard("effects.distracted")
        else:
            actor.effects.discard("effects.distracted")
        if actor.disarm_turns > 0:
            actor.disarm_turns -= 1
        if actor.possessed_turns > 0:
            actor.possessed_turns -= 1
        if actor.infusion_turns > 0:
            actor.infusion_turns -= 1
        if actor.curse_turns > 0:
            actor.curse_turns -= 1
            if actor.curse_turns == 0:
                self.mark_aura_dirty()
        if actor.shot_mark_turns > 0:
            actor.shot_mark_turns -= 1
            if actor.shot_mark_turns == 0:
                self.mark_aura_dirty()
        if actor.wither_turns > 0:
            actor.wither_turns -= 1
        self.update_zoc_flag(actor)
        self.refresh_auras()

    def _flip_mirror_perspective(self, active_policy):
        """Flip `side (0 <-> 1)` and mirror `p_* <-> e_*` stats in-place so Side-1 `CrownJewelsAutopilotPolicy` runs symmetrically."""
        for u in self.actors:
            u.side = 1 - u.side
            if u.faction in (1, 3):
                u.faction = 1 if u.side == 0 else 3
        self.actor_side = 1 - self.actor_side
        self._active_persp_side = 1 - getattr(self, "_active_persp_side", 0)
        self.player_policy = active_policy
        for pk, ek in (
            ("p_dmg", "e_dmg"),
            ("p_hp_dmg", "e_hp_dmg"),
            ("p_arm_dmg", "e_arm_dmg"),
            ("p_actual", "e_actual"),
            ("p_pole", "e_pole"),
            ("p_bolt", "e_bolt"),
            ("p_bow", "e_bow"),
            ("p_sw", "e_sw"),
            ("p_split_sh", "e_split_sh"),
            ("p_ff", "e_ff"),
            ("p_aoe_ff", "e_aoe_ff"),
            ("p_div_ff", "e_div_ff"),
            ("p_waits", "e_waits"),
        ):
            self.stats[pk], self.stats[ek] = self.stats[ek], self.stats[pk]

    def run_battle(
        self,
        player_policy,
        enemy_policy,
        max_rounds: int = 32,
        self_play_mode: bool = False,
        decay_standoff_vital: bool = False,
    ) -> dict:
        """Execute full headless battle to completion or `max_rounds` (formal default: authentic BB combat rules, `decay_standoff_vital=False`)."""
        self.player_policy = player_policy
        self._active_persp_side = 0

        # Gen 64 Section 3.3: Endogenous initial closest distance D_0, bad-terrain ratio rho_bad, natural contact R_0 & R_nat
        init_p = [a for a in self.actors if a.alive and a.side == 0]
        init_e = [a for a in self.actors if a.alive and a.side == 1]
        d0 = min((self.tile_dist(u.tile, e.tile) for u in init_p for e in init_e), default=8)
        rho_bad = float(np.sum(self.bad_terrain)) / float(max(1, self.n_tiles))
        p_proj0 = sum(1.5 for u in init_p if u.is_armed_ranged and self.has_usable_ammo(u))
        e_proj0 = sum(1.5 for e in init_e if e.is_armed_ranged and self.has_usable_ammo(e))
        is_mutual_or_pushed = (self.kind == "mirror") or self_play_mode or (e_proj0 > p_proj0 + 1.5)
        if is_mutual_or_pushed:
            v_close = 2.6 if rho_bad >= 0.25 else 3.5
            r0_contact = int(math.ceil(d0 / v_close)) + 1
        else:
            v_close = 1.8 if rho_bad >= 0.25 else 2.2
            r0_contact = int(math.ceil(d0 / v_close)) + 2
        n_enemy_init = max(1, len(init_e))
        r_nat = r0_contact + int(math.ceil(n_enemy_init / 2.5))

        prev_min_dist = d0
        consec_standoff = 0
        peak_standoff = 0
        enemy_is_crown = hasattr(enemy_policy, "_should_r1_phase1_wait")
        self._track_both_sides_obs = bool(enemy_is_crown)
        if enemy_is_crown:
            self.mark_vis_dirty()
            self.refresh_public_observations()

        while self.round < max_rounds:
            ended, winner = self.is_battle_over()
            if ended:
                break
            round_start_atks = int(self.stats["p_actual"] + self.stats["e_actual"])
            round_start_dmg = int(self.stats["p_dmg"] + self.stats["e_dmg"])
            self.start_new_round()

            while self.turn_queue:
                ended, winner = self.is_battle_over()
                if ended:
                    break
                uid = self.turn_queue.pop(0)
                actor = self.actors[uid]
                if not actor.alive or actor.is_turn_done:
                    continue

                resumed_from_wait = actor.wait_spent
                if not resumed_from_wait:
                    can_act = self.on_actor_turn_start(actor)
                    if not can_act:
                        continue

                # Authentic BB + Pale Sovereign control routing (with symmetric Side-1 perspective when `enemy_policy` is CrownJewels!)
                has_pale_animal_sm = hasattr(player_policy, "step_pale_animal_or_lich")
                is_pale_undead_or_lich = actor.is_lich or (actor.faction == 2 and "undead" in actor.flags)
                is_autopilot_unit = actor.side == 0 and (actor.faction == 1 or (is_pale_undead_or_lich and has_pale_animal_sm))
                policy = player_policy if is_autopilot_unit else enemy_policy
                flip_persp = (actor.side == 1) and enemy_is_crown
                slot_start_ap = actor.ap
                slot_start_mv = actor.tiles_moved_this_turn
                safety = 0
                did_wait_slot = False
                if flip_persp:
                    self._flip_mirror_perspective(enemy_policy)
                try:
                    while actor.alive and not actor.is_turn_done and actor.can_continue_turn() and safety < 12:
                        safety += 1
                        ended, _ = self.is_battle_over()
                        if ended:
                            break
                        if actor.ap < 2 and actor.can_second_wind_wait():
                            if self.trace_actions and self.round <= 4 and not flip_persp:
                                self.record_trace(actor, "wait", "wait", actor.tile)
                            self.wait_actor_turn(actor)
                            did_wait_slot = True
                            break
                        did_wait_or_act = policy.step_turn(self, actor)
                        if did_wait_or_act == "WAIT":
                            if self.trace_actions and self.round <= 4 and not flip_persp:
                                self.record_trace(actor, "wait", "wait", actor.tile)
                            self.wait_actor_turn(actor)
                            did_wait_slot = True
                            break
                        elif did_wait_or_act == "HOLD_END":
                            if actor.can_second_wind_wait():
                                if self.trace_actions and self.round <= 4 and not flip_persp:
                                    self.record_trace(actor, "wait", "wait", actor.tile)
                                self.wait_actor_turn(actor)
                                did_wait_slot = True
                            else:
                                actor.is_turn_done = True
                            break
                        elif did_wait_or_act == "END" or not did_wait_or_act:
                            if actor.can_second_wind_wait():
                                if self.trace_actions and self.round <= 4 and not flip_persp:
                                    self.record_trace(actor, "wait", "wait", actor.tile)
                                self.wait_actor_turn(actor)
                                did_wait_slot = True
                                break
                            if is_autopilot_unit or flip_persp:
                                pub_w = self.get_public_hostile_info()
                                can_meaningful_wait = any(
                                    self.actors[q].alive and not self.actors[q].is_turn_done and (self.actors[q].side == 0 or self.is_visible_to_player(self.actors[q]))
                                    for q in self.turn_queue
                                ) or (self.round <= 2 and (pub_w["has_undiscovered"] or pub_w["fog_discovered"] > 0))
                            else:
                                can_meaningful_wait = any(self.actors[q].alive and not self.actors[q].is_turn_done for q in self.turn_queue)
                            if (
                                safety == 1
                                and not actor.wait_spent
                                and actor.ap == slot_start_ap
                                and actor.tiles_moved_this_turn == slot_start_mv
                                and "perk.rf_decisive" not in actor.perks
                                and can_meaningful_wait
                            ):
                                if self.trace_actions and self.round <= 4 and not flip_persp:
                                    self.record_trace(actor, "wait", "wait", actor.tile)
                                self.wait_actor_turn(actor)
                                did_wait_slot = True
                            else:
                                actor.is_turn_done = True
                            break
                finally:
                    if flip_persp:
                        self._flip_mirror_perspective(player_policy)

                if not did_wait_slot and actor.alive and not actor.is_turn_done:
                    ended_chk, _ = self.is_battle_over()
                    if not ended_chk:
                        actor.is_turn_done = True

                if actor.alive and actor.is_turn_done:
                    self.on_actor_turn_end(actor)
                    if actor.side == 0 and self.round <= 3:
                        self.stats["action_sig"] = int(
                            (
                                (int(self.stats["action_sig"]) * 1103515245 + 12345)
                                ^ (int(actor.uid) * 977 + int(actor.tile) * 31 + int(actor.ap) + int(self.stats["p_actual"]) * 7 + int(self.stats["p_waits"]) * 13)
                            )
                            & 0x7FFFFFFF
                        )

            # End-of-round Gen 64 Section 3.4 terrain-agnostic standoff tracking & Self-Play-ONLY vital-pool decay!
            ended_r, _ = self.is_battle_over()
            if not ended_r:
                round_atks = int(self.stats["p_actual"] + self.stats["e_actual"]) - round_start_atks
                round_dmg = int(self.stats["p_dmg"] + self.stats["e_dmg"]) - round_start_dmg
                act_p = [a for a in self.actors if a.alive and not a.is_non_combatant and a.side == 0 and a.morale != MORALE_FLEEING]
                act_e = [a for a in self.actors if a.alive and not a.is_non_combatant and a.side == 1 and a.morale != MORALE_FLEEING]
                cur_min_dist = min((self.tile_dist(u.tile, e.tile) for u in act_p for e in act_e), default=prev_min_dist)
                lone_vanilla_kite = (not self_play_mode) and len(act_e) <= 1 and len(act_p) >= 2
                if round_atks == 0 and round_dmg == 0 and cur_min_dist >= prev_min_dist and not lone_vanilla_kite:
                    consec_standoff += 1
                    peak_standoff = max(peak_standoff, consec_standoff)
                else:
                    consec_standoff = max(0, consec_standoff - 1)
                prev_min_dist = cur_min_dist

                if self_play_mode and decay_standoff_vital and consec_standoff >= 3:
                    m_st = consec_standoff - 2
                    eta = min(0.25, 0.03 * m_st + 0.015 * (m_st * m_st))
                    keep = 1.0 - eta
                    for u in self.actors:
                        if not u.alive:
                            continue
                        u.hp = max(1, int(math.floor(keep * u.hp)))
                        u.base_body_arm = int(math.floor(keep * u.base_body_arm))
                        if u.body is not None and u.body.cond > 0:
                            u.body.cond = int(math.floor(keep * u.body.cond))
                        u.base_head_arm = int(math.floor(keep * u.base_head_arm))
                        if u.head is not None and u.head.cond > 0:
                            u.head.cond = int(math.floor(keep * u.head.cond))

        ended, winner = self.is_battle_over()
        timed_out = 0 if ended else 1
        nat_win = 1 if (ended and winner == 0) else 0
        nat_loss = 1 if (ended and winner == 1) else 0
        draw = 1 if (ended and winner == 2) else 0

        # Anchor persistent company roster and initial enemy roster strictly to pre-battle snapshot units (`[:init_actor_count]`)
        init_slice = self.actors[: self.init_actor_count]
        extra_slice = self.actors[self.init_actor_count :]
        p_init_bros = [a for a in init_slice if a.side == 0 and not a.is_summon and not a.is_lich and not a.is_non_combatant]
        e_init_bros = [a for a in init_slice if a.side == 1 and not a.is_summon and not a.is_lich and not a.is_non_combatant]
        p_extra = [a for a in extra_slice if a.side == 0 and not a.is_non_combatant]
        e_extra = [a for a in extra_slice if a.side == 1 and not a.is_non_combatant]

        p_bros_alive = sum(1 for a in p_init_bros if a.alive)
        p_bros_start = len(p_init_bros)
        e_alive = sum(1 for a in e_init_bros if a.alive)
        e_start = len(e_init_bros)
        p_extra_spawned = len(p_extra)
        p_extra_killed = sum(1 for a in p_extra if not a.alive)
        e_extra_spawned = len(e_extra)
        e_extra_killed = sum(1 for a in e_extra if not a.alive)

        # Legacy unanchored enemy counts (for side-by-side Gen 64 vs Gen 65 objective audit)
        e_all = [a for a in self.actors if a.side == 1 and not a.is_non_combatant]
        e_alive_all = sum(1 for a in e_all if a.alive)
        e_killed_all = len(e_all) - e_alive_all
        e_hp_all_start = max(1, sum(a.hp_max for a in e_all))
        e_hp_all_rem = sum(a.hp for a in e_all if a.alive)

        chief_alive = 1 if any(a.alive and "isChief" in a.flags and a.side == 0 for a in init_slice) else 0

        p_hp_start = max(1, sum(a.hp_max for a in p_init_bros))
        p_hp_rem = sum(a.hp for a in p_init_bros if a.alive)
        e_hp_start = max(1, sum(a.hp_max for a in e_init_bros))
        e_hp_rem = sum(a.hp for a in e_init_bros if a.alive)

        p_vital_start = max(1, sum(a.hp_max + a.body_armor_max + a.head_armor_max for a in p_init_bros))
        p_vital_rem = sum(a.hp + a.body_armor + a.head_armor for a in p_init_bros if a.alive)
        e_vital_start = max(1, sum(a.hp_max + a.body_armor_max + a.head_armor_max for a in e_init_bros))
        e_vital_rem = sum(a.hp + a.body_armor + a.head_armor for a in e_init_bros if a.alive)

        # Gen 65 unified outcome settlement:
        # - Natural win = 1.0, Natural loss = 0.0
        # - Simultaneous wipe draw = 0.5 in SP/HoF, 0.0 in PvE
        # - Timeout = 0.5 to both sides in SP/HoF (paired with hard timeout-rate gate); 0.0 (unfinished) in PvE
        if nat_win:
            won = 1.0
            legacy_won = 1.0
        elif nat_loss:
            won = 0.0
            legacy_won = 0.0
        elif draw:
            won = 0.5 if self_play_mode else 0.0
            legacy_won = 0.5 if self_play_mode else 0.0
        elif self_play_mode:
            won = 0.5
            legacy_won = 1.0 if p_vital_rem > e_vital_rem else (0.0 if p_vital_rem < e_vital_rem else 0.5)
        else:
            won = 0.0
            legacy_won = 0.0

        over_r = max(0, self.round - r_nat)
        p_time = 0.35 * over_r + 0.08 * (over_r * over_r)
        over_k = max(0, peak_standoff - 1)
        p_standoff = min(45.0, 1.5 * over_k + 2.0 * (over_k * over_k))

        # Structured persistent loss weight: Chief (2.0) > Living Shield Tank (1.25) > Living DPS/Ranged (1.10) > Undead Coffin Zombie (0.70)
        def _calc_core_dead(roster: List[ActorState]) -> float:
            tot = 0.0
            for a in roster:
                if not a.alive:
                    if "isChief" in a.flags:
                        tot += 2.0
                    elif "undead" in a.flags:
                        tot += 0.70
                    elif a.has_shield:
                        tot += 1.25
                    else:
                        tot += 1.10
            return tot

        core_dead = _calc_core_dead(p_init_bros)
        e_core_dead = _calc_core_dead(e_init_bros)

        return {
            "key": self.snap_key,
            "kind": self.kind,
            "camp": self.camp,
            "seed": self.seed,
            "terrain": self.terrain,
            "won": won,
            "legacy_won": legacy_won,
            "nat_win": nat_win,
            "nat_loss": nat_loss,
            "draw": draw,
            "timed_out": timed_out,
            "rounds": self.round,
            "win_rounds": self.round if nat_win == 1 else None,
            "r0_contact": r0_contact,
            "r_nat": r_nat,
            "over_r": over_r,
            "p_time": p_time,
            "standoff_k": peak_standoff,
            "p_standoff": p_standoff,
            "p_init_start": p_bros_start,
            "e_init_start": e_start,
            "p_alive": p_bros_alive,
            "p_dead": p_bros_start - p_bros_alive,
            "core_dead": core_dead,
            "e_core_dead": e_core_dead,
            "p_hp_frac": p_hp_rem / float(p_hp_start),
            "e_hp_frac": e_hp_rem / float(e_hp_start),
            "e_hp_frac_all": e_hp_all_rem / float(e_hp_all_start),
            "p_vital_frac": p_vital_rem / float(p_vital_start),
            "e_vital_frac": e_vital_rem / float(e_vital_start),
            "e_alive": e_alive,
            "e_killed": e_start - e_alive,
            "e_alive_all": e_alive_all,
            "e_killed_all": e_killed_all,
            "p_extra_spawned": p_extra_spawned,
            "p_extra_killed": p_extra_killed,
            "e_extra_spawned": e_extra_spawned,
            "e_extra_killed": e_extra_killed,
            "chief_alive": chief_alive,
            **self.stats,
        }


# Helper method bound onto ActorState
def _round_le_2_opp(self: ActorState, cur_round: int) -> bool:
    return cur_round <= 2 and "perk.rf_opportunist" in self.perks


ActorState.round_le_2_opportunist = _round_le_2_opp
