#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Reforged 0.9.3 Compliant 11-Family Enemy Spawner & 7-Doctrine Player Builder (Gen 92 Block 0).

Enforces strict Reforged 0.9.3 `dynamic_spawns/parties/*.nut` rules verified directly from
`data/mod_reforged_core_0.9.3.zip`:
  - ZERO `PaleCrusaders` anywhere (no Crusader troop keys, no `CrusaderBastion_*` placeholders).
  - ZERO silent fallback (`_pick_proto`, `next(iter(...))`, substring fuzzy matching strictly forbidden).
    Missing required troop keys raise explicit `KeyError`; missing required gen92 bank raises `FileNotFoundError`.
  - Exact vanilla/Reforged naming corrections:
      * `BarbarianChosen` (200 HP) == Barbarian King (`HardMax = 1`)
      * `BarbarianChampion` (130 HP) == regular Chosen
      * `BarbarianReaver` -> explicit alias to `BarbarianMarauder` (120 HP, display name "Reaver")
  - Explicit `*Bodyguard` -> base script aliases where Reforged shares base actor stats.
  - Multi-variant sampling (`variants_by_troop_key`) when `gen92_reforged_enemy_templates.json` is present.
  - Single-armor & Steady-morale invariants (`da_v == 0`, `e_da_v == 0`, `human_morale_lt3 == 0`).
  - All 7 canonical Gen 92 player doctrines (`D0..D6`) matching `Gen 92方案.md` §3 Step 1.1A priority rules.
"""
from __future__ import annotations

import argparse
import copy
import functools
import hashlib
import json
import math
import random
import sys
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Set, Tuple

HBB_DIR = Path(__file__).resolve().parent
MOD_SRC = HBB_DIR.parents[1]
GAME_ROOT = HBB_DIR.parents[2]
DATA_DIR = HBB_DIR / "data"

for _p in (GAME_ROOT, MOD_SRC, HBB_DIR):
    if str(_p) not in sys.path:
        sys.path.insert(0, str(_p))

from tools.headless_bb.build_cross_origin_gen83 import (  # noqa: E402
    _adjust_built_actor,
    _extract_pale_player_templates,
    build_davkul_roster,
    build_lone_wolf_roster,
    build_mercenaries_roster,
    build_peasant_roster,
    place_pale_roster,
)
from tools.headless_bb.build_cross_origin_gen85 import _ensure_pale_bannerman  # noqa: E402
from tools.headless_bb.build_cross_origin_gen86 import (  # noqa: E402
    _build_early_day1_25_roster,
    _sanitize_human_armor_and_morale,
)
from tools.headless_bb.build_cross_origin_gen88 import _clone_enemy_g88  # noqa: E402
from tools.headless_bb.build_hard_gen885 import (  # noqa: E402
    _apply_player_drift_rules,
    _gen_g885_map,
    _pick_tiles_wide,
    _promote_champion,
)
from tools.headless_bb.build_living_track_b import (  # noqa: E402
    HOLDOUT_SEEDS,
    TRAIN_SEEDS,
    build_living_b_glad_elite_12,
    build_living_b_midlate_12,
)
from tools.headless_bb.build_track_d import (  # noqa: E402
    _ammo_arrows,
    _ammo_bolts,
    _build_actor,
    _make_skill,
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
    _w_shortbow,
    _w_warbow,
)
from claude_project.g91.build_g91_blind_sets import (  # noqa: E402
    EVEN_DIRS,
    ODD_DIRS,
    WEAPON_SKILL_IDS,
    _bfs_reachable,
    _ensure_inspiring_bannerman_2nd_row,
    _equip_fighting_spear_shield,
    _equip_front_flank_spearwall_bros,
    _equip_heavy_xbow,
    _gen_camp_fort_map,
    _hex_neighbors,
    _is_banner_actor,
    _is_ranged_actor,
    _pick_camp_enemy_tiles,
    _pick_camp_player_tiles,
    _pick_two_row_player_tiles,
    _recompute_actor_derived_props,
)

GEN88_TEMPLATES_PATH = DATA_DIR / "gen88_live_enemy_templates.json"
GEN92_TEMPLATES_PATH = DATA_DIR / "gen92_reforged_enemy_templates.json"


@functools.lru_cache(maxsize=8)
def _cached_pale_player_templates(proto_seeds: Tuple[int, ...]) -> Dict[str, dict]:
    return _extract_pale_player_templates(proto_seeds)

# ======================================================================================
# Canonical Gen 92 Families & Doctrines (0% PaleCrusaders)
# ======================================================================================

ELEVEN_FAMILIES: Tuple[str, ...] = (
    "Barbarians",
    "Beasts",
    "Draugr",
    "AncientDead",
    "Necromancers",
    "Orcs",
    "Goblins",
    "Brigands",
    "Nomads",
    "Nobles",
    "Southern",
)

SEVEN_DOCTRINES: Tuple[str, ...] = (
    "PaleSovereign",       # D0
    "LoneWolfElite",       # D1
    "GladiatorsNimble",    # D2
    "PeasantSwarm",        # D3
    "SpearwallPhalanx",    # D4
    "GunlineCrossbow",     # D5
    "HeavyMeleeVanguard",  # D6
)

DOCTRINE_TO_ID: Dict[str, int] = {d: i for i, d in enumerate(SEVEN_DOCTRINES)}

SUPPORTED_TERRAINS: Tuple[str, ...] = (
    "plains",
    "hills",
    "snow_deep",
    "swamp_assault",
    "desert",
    "camp_fort",
)

# Explicit, documented alias mapping table ONLY (NO fuzzy or substring matching).
EXPLICIT_TROOP_ALIASES: Dict[str, str] = {
    # Barbarian naming disambiguation (barbarian_units.nut:27)
    "BarbarianReaver": "BarbarianMarauder",        # Vanilla/Reforged display "Reaver" == BarbarianMarauder (120 HP)
    "BarbarianChosenKing": "BarbarianChosen",      # 200 HP Barbarian King (HardMax = 1)
    "BarbarianChosenUnit": "BarbarianChampion",    # 130 HP regular Chosen
    # Explicit *Bodyguard -> base script aliases where Reforged shares base actor stats
    "DirewolfBodyguard": "Direwolf",
    "SpiderBodyguard": "Spider",
    "SkeletonHeavyBodyguard": "SkeletonHeavy",
    "RF_SkeletonHeavyEliteBodyguard": "RF_SkeletonHeavyElite",
    "ZombieBodyguard": "Zombie",
    "ZombieYeomanBodyguard": "ZombieYeoman",
    "ZombieKnightBodyguard": "ZombieKnight",
    "RF_DraugrThrallBodyguard": "RF_DraugrThrall",
    "RF_DraugrWarriorBodyguard": "RF_DraugrWarrior",
    "RF_DraugrHuskarlBodyguard": "RF_DraugrHuskarl",
    # Reforged Priest weapon-variant spawn IDs sharing the base SkeletonPriest script
    "SkeletonPriestP": "SkeletonPriest",
    "SkeletonPriestPP": "SkeletonPriest",
    "SkeletonPriestPH": "SkeletonPriest",
    "SkeletonPriestHH": "SkeletonPriest",
}

# Family-legal StartingResources bounds for `[60%, 85%]` auto-bisection calibration.
# Upper caps align with Reforged/vanilla party comments in `dynamic_spawns/parties/*.nut`.
FAMILY_RES_BOUNDS: Dict[str, Tuple[int, int]] = {
    "Barbarians": (180, 900),    # barbarian_parties.nut: Cost 48-900
    "Beasts": (160, 650),        # beast_parties.nut: Direwolves/Hyenas <= 650, Hexen <= 500
    "Draugr": (220, 950),        # draugr_parties.nut: Barrows/Crypt/Fane (900+ unlocks Fane multi-hero)
    "AncientDead": (200, 720),   # undead_parties.nut: Cost 52-625 (extended slightly for high-tier camps)
    "Necromancers": (160, 680),  # zombie/scourge_parties.nut: Cost 54-516 (+Necro/FleshGolem camps)
    "Orcs": (200, 820),          # orc_parties.nut: lerpClamp upper 820
    "Goblins": (200, 720),       # goblin_parties.nut: Cost 50-695
    "Brigands": (200, 780),      # bandit_parties.nut: Cost 45-600 (+Baron/mercenary camps)
    "Nomads": (200, 770),        # nomad_parties.nut: Cost 60-770
    "Nobles": (220, 780),        # noble_parties.nut: Cost 95-635 (700+ triggers 80% upgrade chance)
    "Southern": (220, 770),      # southern_parties.nut: Cost 95-770
}

# Explicit family Reforged cost caps enforced in `validate_reforged_party`.
FAMILY_COST_CAPS: Dict[str, int] = {
    "Barbarians": 900,
    "Beasts": 700,
    "Draugr": 1000,
    "AncientDead": 780,
    "Necromancers": 740,
    "Orcs": 880,
    "Goblins": 760,
    "Brigands": 820,
    "Nomads": 820,
    "Nobles": 840,
    "Southern": 820,
}

# Approximate troop costs. Note: vanilla `.cnut` scripts are encrypted, so values
# explicitly noted in Reforged `.nut` comments (SandGolem=42, SandGolemHIGH=129, Hexe=50,
# BarbarianMarauder~73/2, VampireLord=2*Vampire) are anchored directly; others are
# canonical vanilla/Reforged spawn-cost estimates for budget pacing and hard-cap audits.
REFORGED_UNIT_COST: Dict[str, int] = {
    # Barbarians
    "BarbarianThrall": 14,
    "BarbarianMarauder": 26,
    "BarbarianChampion": 42,
    "BarbarianChosen": 75,         # Barbarian King boss (HardMax = 1)
    "BarbarianDrummer": 22,
    "BarbarianBeastmaster": 22,
    "BarbarianUnhold": 55,
    "BarbarianUnholdFrost": 68,
    "Warhound": 12,
    # Beasts
    "Direwolf": 20,
    "DirewolfHIGH": 30,
    "GhoulLOW": 9,
    "Ghoul": 18,
    "GhoulHIGH": 34,
    "Hyena": 20,
    "HyenaHIGH": 30,
    "Spider": 12,
    "Serpent": 26,
    "Unhold": 50,
    "UnholdFrost": 64,
    "UnholdBog": 56,
    "Schrat": 72,
    "Lindwurm": 115,
    "lindwurm_tail": 0,            # Always paired free with head Lindwurm
    "Hexe": 50,                    # Exact from beast_units.nut
    "SandGolem": 15,               # Vanilla ~15; Reforged small-pack baseline
    "SandGolemMEDIUM": 42,         # Exact from beast_units.nut
    # Draugr
    "RF_DraugrThrall": 18,
    "RF_DraugrWarrior": 30,
    "RF_DraugrHuskarl": 44,
    "RF_DraugrShaman": 42,
    "RF_DraugrHero": 64,
    "RF_DraugrHero_champ": 82,
    # AncientDead
    "SkeletonLight": 13,
    "SkeletonMedium": 22,
    "SkeletonMediumPolearm": 24,
    "RF_SkeletonMediumElite": 30,
    "RF_SkeletonMediumElitePolearm": 32,
    "SkeletonHeavy": 36,
    "RF_SkeletonHeavyElite": 44,
    "RF_SkeletonDecanus": 34,
    "RF_SkeletonCenturion": 48,
    "RF_SkeletonLegatus": 64,
    "RF_SkeletonLegatus_champ": 80,
    "SkeletonPriest": 42,
    "Vampire": 40,
    "RF_VampireLord": 80,          # 2 * Vampire cost from undead_blocks.nut
    # Necromancers / Scourge
    "Necromancer": 38,
    "Zombie": 6,
    "ZombieYeoman": 14,
    "ZombieNomad": 15,
    "ZombieKnight": 32,
    "RF_ZombieHero": 44,
    "Ghost": 20,
    "RF_Hollenhund": 26,
    "RF_Banshee": 48,
    "LesserFleshGolem": 26,
    "GreaterFleshGolem": 52,
    "RF_ZombieOrcYoung": 16,
    "RF_ZombieOrcBerserker": 30,
    "RF_ZombieOrcWarrior": 42,
    "RF_ZombieOrcWarlord": 64,
    # Orcs
    "OrcYoung": 16,
    "OrcBerserker": 28,
    "OrcWarrior": 38,
    "OrcWarlord": 65,
    # Goblins
    "GoblinSkirmisher": 16,
    "GoblinAmbusher": 22,
    "GoblinWolfrider": 28,
    "GoblinShaman": 38,
    "GoblinOverseer": 44,
    "GoblinOverseer_champ": 58,
    # Brigands
    "BanditThug": 9,
    "RF_BanditThugTough": 13,
    "RF_BanditPillager": 15,
    "RF_BanditPillagerTough": 19,
    "RF_BanditVandal": 18,
    "BanditRaider": 22,
    "RF_BanditRaiderTough": 27,
    "RF_BanditOutlaw": 25,
    "RF_BanditMarauder": 32,
    "RF_BanditMarauderTough": 38,
    "RF_BanditHighwayman": 34,
    "BanditMarksmanLOW": 11,
    "BanditMarksman": 20,
    "RF_BanditSharpshooter": 29,
    "BanditLeader": 44,
    "RF_BanditBaron": 62,
    "MasterArcher": 46,
    "HedgeKnight": 56,
    "HedgeKnight_champ": 72,
    "Swordmaster": 52,
    "ArmoredWardog": 16,
    # Nomads
    "NomadCutthroat": 12,
    "NomadSlinger": 12,
    "NomadOutlaw": 22,
    "NomadArcher": 24,
    "NomadLeader": 44,
    "NomadLeader_champ": 58,
    "Executioner": 48,
    "DesertStalker": 48,
    "DesertDevil": 48,
    # Nobles
    "Footman": 22,
    "RF_FootmanHeavy": 30,
    "Billman": 24,
    "RF_BillmanHeavy": 32,
    "Arbalester": 26,
    "RF_ArbalesterHeavy": 34,
    "StandardBearer": 26,
    "RF_Herald": 38,
    "RF_HeraldsBodyguard": 28,
    "Sergeant": 36,
    "RF_Marshal": 48,
    "Greatsword": 38,
    "RF_ManAtArms": 38,
    "RF_Fencer": 36,
    "Knight": 52,
    "Knight_champ": 68,
    "RF_KnightAnointed": 64,
    "RF_Squire": 22,
    # Southern
    "Conscript": 19,
    "ConscriptPolearm": 22,
    "Gunner": 32,
    "Assassin": 38,
    "Officer": 44,
    "Mortar": 52,
    "Engineer": 16,
    "Slave": 8,
}

# Family terrain mappings for camp_fort & default field slots
FAMILY_DEFAULT_TERRAIN_A: Dict[str, str] = {
    "Barbarians": "plains",
    "Beasts": "plains",
    "Draugr": "hills",
    "AncientDead": "plains",
    "Necromancers": "plains",
    "Orcs": "hills",
    "Goblins": "hills",
    "Brigands": "plains",
    "Nomads": "desert",
    "Nobles": "plains",
    "Southern": "desert",
}

FAMILY_DEFAULT_TERRAIN_B: Dict[str, str] = {
    "Barbarians": "snow_deep",
    "Beasts": "swamp_assault",
    "Draugr": "snow_deep",
    "AncientDead": "camp_fort",
    "Necromancers": "camp_fort",
    "Orcs": "camp_fort",
    "Goblins": "camp_fort",
    "Brigands": "camp_fort",
    "Nomads": "camp_fort",
    "Nobles": "hills",
    "Southern": "camp_fort",
}

FAMILY_CAMP_ARCH: Dict[str, str] = {
    "Barbarians": "Brigands",
    "Beasts": "Orcs",
    "Draugr": "AncientNecro",
    "AncientDead": "AncientNecro",
    "Necromancers": "AncientNecro",
    "Orcs": "Orcs",
    "Goblins": "Goblins",
    "Brigands": "Brigands",
    "Nomads": "Nomads",
    "Nobles": "Brigands",
    "Southern": "Southern",
}

# Sub-ecosystems for Beasts (`beast_parties.nut`)
BEAST_SUBMODES: Tuple[str, ...] = (
    "Unhold",
    "UnholdFrost",
    "UnholdBog",
    "HexenAndMore_unholds",
    "HexenAndMore_schrats",
    "HexenAndMore_direwolves",
    "HexenAndMore_spiders",
    "HexenAndMore_ghouls",
    "HexenAndMore_bandits",
    "Lindwurm",
    "Schrat",
    "Direwolf",
    "Ghoul",
    "Hyena",
    "Serpent",
    "Spider",
    "SandGolem",
)

ANCIENT_FORBIDDEN_KEYS: Set[str] = {
    "Zombie", "ZombieYeoman", "ZombieNomad", "ZombieKnight", "RF_ZombieHero",
    "Necromancer", "LesserFleshGolem", "GreaterFleshGolem", "RF_Banshee", "Ghost",
    "RF_Hollenhund", "RF_ZombieOrcYoung", "RF_ZombieOrcBerserker",
    "RF_ZombieOrcWarrior", "RF_ZombieOrcWarlord",
}

NECRO_FORBIDDEN_KEYS: Set[str] = {
    "SkeletonLight", "SkeletonMedium", "SkeletonMediumPolearm",
    "RF_SkeletonMediumElite", "RF_SkeletonMediumElitePolearm",
    "SkeletonHeavy", "RF_SkeletonHeavyElite",
    "RF_SkeletonDecanus", "RF_SkeletonCenturion",
    "RF_SkeletonLegatus", "RF_SkeletonLegatus_champ",
    "SkeletonPriest", "Vampire", "RF_VampireLord",
}

BANDIT_CORE_KEYS: Set[str] = {
    "BanditThug", "RF_BanditThugTough",
    "RF_BanditPillager", "RF_BanditPillagerTough",
    "RF_BanditVandal", "RF_BanditOutlaw",
    "BanditRaider", "RF_BanditRaiderTough",
    "RF_BanditMarauder", "RF_BanditMarauderTough",
    "RF_BanditHighwayman",
    "BanditMarksmanLOW", "BanditMarksman", "RF_BanditSharpshooter",
}


# ======================================================================================
# Strict Template Bank (ZERO silent fallback, ZERO PaleCrusaders)
# ======================================================================================

def _is_crusader_name(name: str) -> bool:
    return "crusader" in name.lower()


def _normalize_troop_key(key: str) -> str:
    if _is_crusader_name(key):
        raise AssertionError(f"FORBIDDEN PaleCrusaders troop key encountered: {key!r}")
    return EXPLICIT_TROOP_ALIASES.get(key, key)


@dataclass
class ReforgedTemplateBank:
    by_troop_key: Dict[str, dict] = field(default_factory=dict)
    variants_by_troop_key: Dict[str, List[dict]] = field(default_factory=dict)
    gen92_loaded: bool = False
    gen88_path: str = ""
    gen92_path: str = ""

    def has(self, troop_key: str) -> bool:
        canon = _normalize_troop_key(troop_key)
        if self.variants_by_troop_key.get(canon):
            return True
        return canon in self.by_troop_key

    def resolve(self, troop_key: str, rng: random.Random) -> dict:
        canon = _normalize_troop_key(troop_key)
        variants = self.variants_by_troop_key.get(canon)
        if variants:
            picked = variants[rng.randrange(len(variants))]
            return copy.deepcopy(picked)
        if canon in self.by_troop_key:
            return copy.deepcopy(self.by_troop_key[canon])
        raise KeyError(
            f"Missing Reforged troop template {troop_key!r} (canonical={canon!r}) in template bank "
            f"(gen92_loaded={self.gen92_loaded}, known={len(self.by_troop_key)}). "
            f"Silent fallback is strictly disabled!"
        )

    def avail(self, keys: Sequence[str]) -> List[str]:
        return [k for k in keys if self.has(k)]


_CACHED_BANK: Optional[Tuple[bool, ReforgedTemplateBank]] = None


def load_reforged_template_bank(
    gen88_path: Path = GEN88_TEMPLATES_PATH,
    gen92_path: Path = GEN92_TEMPLATES_PATH,
    require_gen92: bool = False,
) -> ReforgedTemplateBank:
    """Load `gen88_live_enemy_templates.json` (read-only) merged with `gen92_reforged_enemy_templates.json`."""
    if not gen88_path.exists():
        raise FileNotFoundError(f"Missing required gen88 template file: {gen88_path}")
    if require_gen92 and not gen92_path.exists():
        raise FileNotFoundError(
            f"Missing required gen92 Reforged template file: {gen92_path}. "
            f"Run Step 0.2 live capture first or pass require_gen92=False."
        )

    bank = ReforgedTemplateBank(
        gen88_path=str(gen88_path),
        gen92_path=str(gen92_path) if gen92_path.exists() else "",
    )

    raw88 = json.loads(gen88_path.read_text("utf-8"))
    for tk, tmpl in raw88.get("by_troop_key", {}).items():
        if _is_crusader_name(tk):
            continue
        if isinstance(tmpl, dict) and not _is_crusader_name(str(tmpl.get("cls", ""))):
            bank.by_troop_key[tk] = copy.deepcopy(tmpl)

    if gen92_path.exists():
        raw92 = json.loads(gen92_path.read_text("utf-8"))
        bank.gen92_loaded = True
        for tk, tmpl in raw92.get("by_troop_key", {}).items():
            if _is_crusader_name(tk):
                continue
            if isinstance(tmpl, dict) and not _is_crusader_name(str(tmpl.get("cls", ""))):
                bank.by_troop_key[tk] = copy.deepcopy(tmpl)
        for tk, vlist in raw92.get("variants_by_troop_key", {}).items():
            if _is_crusader_name(tk):
                continue
            if isinstance(vlist, list):
                clean_vs = [
                    copy.deepcopy(v)
                    for v in vlist
                    if isinstance(v, dict) and not _is_crusader_name(str(v.get("cls", "")))
                ]
                if clean_vs:
                    bank.variants_by_troop_key[tk] = clean_vs
                    if tk not in bank.by_troop_key:
                        bank.by_troop_key[tk] = copy.deepcopy(clean_vs[0])

    return bank


def get_default_bank(require_gen92: bool = False) -> ReforgedTemplateBank:
    global _CACHED_BANK
    if _CACHED_BANK is not None:
        cached_req, bank = _CACHED_BANK
        if (not require_gen92) or bank.gen92_loaded:
            return bank
        _ = cached_req
    bank = load_reforged_template_bank(require_gen92=require_gen92)
    _CACHED_BANK = (require_gen92, bank)
    return bank


def estimate_party_cost(troops_list: Sequence[str]) -> int:
    total = 0
    for tk in troops_list:
        canon = _normalize_troop_key(tk)
        if canon not in REFORGED_UNIT_COST:
            raise KeyError(f"Unknown Reforged unit cost for troop key {tk!r} (canonical={canon!r})")
        total += REFORGED_UNIT_COST[canon]
    return total


# ======================================================================================
# Hard-Cap Validator for ALL 11 Reforged 0.9.3 Enemy Families
# ======================================================================================

def validate_reforged_party(
    family: str,
    troops_list: Sequence[str],
    starting_res: int,
    is_camp: bool,
    *,
    enforce_cost_cap: bool = True,
) -> dict:
    """Strictly validate one enemy party against Reforged 0.9.3 rules. Raises `AssertionError` on violation."""
    assert family in ELEVEN_FAMILIES, f"Unsupported or forbidden family: {family!r} (allowed={ELEVEN_FAMILIES})"
    assert len(troops_list) >= 1, f"{family}: empty troop list!"

    canon_list = [_normalize_troop_key(k) for k in troops_list]
    for k in canon_list:
        assert not _is_crusader_name(k), f"{family}: forbidden PaleCrusaders troop {k!r}!"

    cnt = Counter(canon_list)
    n_total = len(canon_list)
    cost = estimate_party_cost(canon_list)

    if enforce_cost_cap and family in FAMILY_COST_CAPS:
        cap = FAMILY_COST_CAPS[family]
        assert cost <= cap, f"{family}: Reforged cost {cost} exceeds cap {cap} (res={starting_res}, troops={dict(cnt)})"

    if family == "Barbarians":
        assert cnt["BarbarianChosen"] <= 1, f"Barbarians: BarbarianChosen (King, 200 HP)={cnt['BarbarianChosen']} > 1!"
        assert cnt["BarbarianDrummer"] <= 2, f"Barbarians: BarbarianDrummer={cnt['BarbarianDrummer']} > 2!"
        if cnt["BarbarianDrummer"] == 2:
            assert starting_res >= 650 and is_camp, (
                f"Barbarians: 2 Drummers require high-res camp (res={starting_res}, is_camp={is_camp})"
            )
        assert cnt["BarbarianBeastmaster"] <= 2, f"Barbarians: BarbarianBeastmaster={cnt['BarbarianBeastmaster']} > 2!"
        n_unh = cnt["BarbarianUnhold"] + cnt["BarbarianUnholdFrost"]
        assert n_unh <= 2, f"Barbarians: total BarbarianUnholds={n_unh} > 2!"
        assert n_unh <= 2 * cnt["BarbarianBeastmaster"], (
            f"Barbarians: Unholds ({n_unh}) must be paired with Beastmasters ({cnt['BarbarianBeastmaster']})!"
        )
        assert cost <= 900, f"Barbarians: total Reforged cost {cost} > 900!"
        allowed = {
            "BarbarianThrall", "BarbarianMarauder", "BarbarianChampion", "BarbarianChosen",
            "BarbarianDrummer", "BarbarianBeastmaster", "BarbarianUnhold", "BarbarianUnholdFrost", "Warhound",
        }
        assert set(cnt.keys()).issubset(allowed), f"Barbarians: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "Beasts":
        n_hexe = cnt["Hexe"]
        n_lw = cnt["Lindwurm"]
        n_lwt = cnt["lindwurm_tail"]
        assert n_lwt == n_lw, f"Beasts: Lindwurm head ({n_lw}) != tail ({n_lwt})!"
        if n_hexe > 0:
            assert 1 <= n_hexe <= 3, f"Beasts/HexenAndMore: Hexe={n_hexe} not in [1, 3]!"
            assert cnt["UnholdFrost"] == 0, "Beasts/HexenAndMore: UnholdFrost strictly forbidden with Hexe!"
            assert n_lw == 0 and cnt["Hyena"] == 0 and cnt["HyenaHIGH"] == 0 and cnt["Serpent"] == 0 and cnt["SandGolem"] == 0 and cnt["SandGolemMEDIUM"] == 0, (
                f"Beasts/HexenAndMore: disallowed species mixed with Hexe: {dict(cnt)}"
            )
            escort_groups: List[str] = []
            if cnt["Unhold"] + cnt["UnholdBog"] > 0:
                escort_groups.append("unholds")
                assert cnt["Unhold"] + cnt["UnholdBog"] <= 5, (
                    f"Beasts/HexenAndMore: Unhold+UnholdBog={cnt['Unhold'] + cnt['UnholdBog']} > 5!"
                )
            if cnt["Schrat"] > 0:
                escort_groups.append("schrats")
                assert cnt["Schrat"] <= 5, f"Beasts/HexenAndMore: Schrat={cnt['Schrat']} > 5!"
            if cnt["Spider"] > 0:
                escort_groups.append("spiders")
            if cnt["GhoulLOW"] + cnt["Ghoul"] + cnt["GhoulHIGH"] > 0:
                escort_groups.append("ghouls")
            if any(k in BANDIT_CORE_KEYS for k in cnt):
                escort_groups.append("bandits")
            has_dw = (cnt["Direwolf"] + cnt["DirewolfHIGH"]) > 0
            if has_dw and not (escort_groups in (["unholds"], ["schrats"]) and starting_res >= 350):
                escort_groups.append("direwolves")
            assert len(escort_groups) == 1, (
                f"Beasts/HexenAndMore: must have EXACTLY 1 escort subgroup, got {escort_groups} ({dict(cnt)})"
            )
        else:
            # Pure single-ecosystem sub-party modes
            species_tags: Set[str] = set()
            for k in cnt:
                if k == "Unhold":
                    species_tags.add("Unhold")
                elif k == "UnholdFrost":
                    species_tags.add("UnholdFrost")
                elif k == "UnholdBog":
                    species_tags.add("UnholdBog")
                elif k in ("Lindwurm", "lindwurm_tail"):
                    species_tags.add("Lindwurm")
                elif k == "Schrat":
                    species_tags.add("Schrat")
                elif k in ("Direwolf", "DirewolfHIGH"):
                    species_tags.add("Direwolf")
                elif k in ("GhoulLOW", "Ghoul", "GhoulHIGH"):
                    species_tags.add("Ghoul")
                elif k in ("Hyena", "HyenaHIGH"):
                    species_tags.add("Hyena")
                elif k == "Serpent":
                    species_tags.add("Serpent")
                elif k == "Spider":
                    species_tags.add("Spider")
                elif k in ("SandGolem", "SandGolemMEDIUM"):
                    species_tags.add("SandGolem")
                else:
                    raise AssertionError(f"Beasts: unexpected unit {k!r} in pure beast party!")
            assert len(species_tags) == 1, f"Beasts: cross-species stitching forbidden: {species_tags} ({dict(cnt)})"
            tag = next(iter(species_tags))
            if tag == "UnholdFrost":
                assert cnt["UnholdFrost"] <= 4, f"Beasts/UnholdFrost: {cnt['UnholdFrost']} > 4!"
            elif tag == "UnholdBog":
                assert cnt["UnholdBog"] <= 5, f"Beasts/UnholdBog: {cnt['UnholdBog']} > 5!"
            elif tag == "Lindwurm":
                assert 1 <= cnt["Lindwurm"] <= 4, f"Beasts/Lindwurm: {cnt['Lindwurm']} not in [1, 4]!"
            elif tag == "Schrat":
                assert 1 <= cnt["Schrat"] <= 5, f"Beasts/Schrat: {cnt['Schrat']} not in [1, 5]!"
            elif tag == "SandGolem":
                assert cnt["SandGolemMEDIUM"] <= max(1, int(math.floor(n_total * 0.30 + 1e-9))) if n_total >= 4 else True

    elif family == "Draugr":
        assert cnt["RF_DraugrShaman"] == 1, (
            f"Draugr: RF_DraugrShaman MUST be == 1 across all 3 tiers, got {cnt['RF_DraugrShaman']}!"
        )
        allowed = {
            "RF_DraugrThrall", "RF_DraugrWarrior", "RF_DraugrHuskarl",
            "RF_DraugrShaman", "RF_DraugrHero", "RF_DraugrHero_champ",
        }
        assert set(cnt.keys()).issubset(allowed), f"Draugr: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "AncientDead":
        bad = set(cnt.keys()) & ANCIENT_FORBIDDEN_KEYS
        assert not bad, f"AncientDead: forbidden Necro/Scourge units mixed in: {bad}"
        assert cnt["RF_SkeletonDecanus"] <= 3, f"AncientDead: Decanus={cnt['RF_SkeletonDecanus']} > 3!"
        assert cnt["RF_SkeletonCenturion"] <= 2, f"AncientDead: Centurion={cnt['RF_SkeletonCenturion']} > 2!"
        n_leg = cnt["RF_SkeletonLegatus"] + cnt["RF_SkeletonLegatus_champ"]
        assert n_leg <= 1, f"AncientDead: Legatus={n_leg} > 1!"
        assert cnt["SkeletonPriest"] <= 2, f"AncientDead: SkeletonPriest={cnt['SkeletonPriest']} > 2!"
        assert cnt["Vampire"] <= 3, f"AncientDead: Vampire={cnt['Vampire']} > 3!"
        assert cnt["RF_VampireLord"] <= 1, f"AncientDead: RF_VampireLord={cnt['RF_VampireLord']} > 1!"
        allowed = {
            "SkeletonLight", "SkeletonMedium", "SkeletonMediumPolearm",
            "RF_SkeletonMediumElite", "RF_SkeletonMediumElitePolearm",
            "SkeletonHeavy", "RF_SkeletonHeavyElite",
            "RF_SkeletonDecanus", "RF_SkeletonCenturion",
            "RF_SkeletonLegatus", "RF_SkeletonLegatus_champ",
            "SkeletonPriest", "Vampire", "RF_VampireLord",
        }
        assert set(cnt.keys()).issubset(allowed), f"AncientDead: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "Necromancers":
        bad = set(cnt.keys()) & NECRO_FORBIDDEN_KEYS
        assert not bad, f"Necromancers: forbidden Ancient/Vampire units mixed in: {bad}"
        assert 1 <= cnt["Necromancer"] <= 2, f"Necromancers: Necromancer={cnt['Necromancer']} not in [1, 2]!"
        assert cnt["RF_Hollenhund"] <= 3, f"Necromancers: RF_Hollenhund={cnt['RF_Hollenhund']} > 3!"
        assert cnt["RF_Banshee"] <= 1, f"Necromancers: RF_Banshee={cnt['RF_Banshee']} > 1!"
        assert cnt["RF_ZombieOrcWarlord"] <= 1, f"Necromancers: RF_ZombieOrcWarlord={cnt['RF_ZombieOrcWarlord']} > 1!"
        allowed = {
            "Necromancer", "Zombie", "ZombieYeoman", "ZombieNomad", "ZombieKnight", "RF_ZombieHero",
            "Ghost", "RF_Hollenhund", "RF_Banshee", "LesserFleshGolem", "GreaterFleshGolem",
            "RF_ZombieOrcYoung", "RF_ZombieOrcBerserker", "RF_ZombieOrcWarrior", "RF_ZombieOrcWarlord",
        }
        assert set(cnt.keys()).issubset(allowed), f"Necromancers: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "Orcs":
        assert cnt["OrcWarlord"] <= 1, f"Orcs: OrcWarlord={cnt['OrcWarlord']} > 1!"
        if cnt["OrcWarlord"] >= 1:
            assert cnt["OrcWarrior"] >= 2, (
                f"Orcs: OrcWarlord requires >= 2 OrcWarrior, got {cnt['OrcWarrior']}!"
            )
        allowed = {"OrcYoung", "OrcBerserker", "OrcWarrior", "OrcWarlord"}
        assert set(cnt.keys()).issubset(allowed), f"Orcs: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "Goblins":
        sh_cap = 2 if is_camp else 3
        assert cnt["GoblinShaman"] <= sh_cap, f"Goblins: GoblinShaman={cnt['GoblinShaman']} > {sh_cap} (is_camp={is_camp})!"
        n_ov = cnt["GoblinOverseer"] + cnt["GoblinOverseer_champ"]
        assert n_ov <= 1, f"Goblins: GoblinOverseer={n_ov} > 1!"
        allowed = {
            "GoblinSkirmisher", "GoblinAmbusher", "GoblinWolfrider",
            "GoblinShaman", "GoblinOverseer", "GoblinOverseer_champ",
        }
        assert set(cnt.keys()).issubset(allowed), f"Goblins: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "Brigands":
        assert cnt["BanditLeader"] <= 2, f"Brigands: BanditLeader={cnt['BanditLeader']} > 2!"
        assert cnt["RF_BanditBaron"] <= (1 if is_camp else 0), (
            f"Brigands: RF_BanditBaron={cnt['RF_BanditBaron']} (camp-only, is_camp={is_camp})!"
        )
        n_merc = cnt["MasterArcher"] + cnt["HedgeKnight"] + cnt["HedgeKnight_champ"] + cnt["Swordmaster"]
        assert n_merc / max(1, n_total) <= 0.20 + 1e-9, (
            f"Brigands: mercenary elite ratio {n_merc}/{n_total} > 0.20!"
        )
        allowed = BANDIT_CORE_KEYS | {
            "BanditLeader", "RF_BanditBaron",
            "MasterArcher", "HedgeKnight", "HedgeKnight_champ", "Swordmaster",
            "Wardog", "ArmoredWardog",
        }
        assert set(cnt.keys()).issubset(allowed), f"Brigands: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "Nomads":
        n_nl = cnt["NomadLeader"] + cnt["NomadLeader_champ"]
        assert n_nl <= 2, f"Nomads: NomadLeader={n_nl} > 2!"
        n_el = cnt["Executioner"] + cnt["DesertStalker"] + cnt["DesertDevil"]
        assert n_el / max(1, n_total) <= 0.30 + 1e-9, (
            f"Nomads: elite ratio {n_el}/{n_total} > 0.30!"
        )
        assert cnt["SandGolem"] == 0 and cnt["SandGolemMEDIUM"] == 0, "Nomads: NO SandGolem in Nomad parties!"
        allowed = {
            "NomadCutthroat", "NomadOutlaw", "NomadSlinger", "NomadArcher",
            "NomadLeader", "NomadLeader_champ",
            "Executioner", "DesertStalker", "DesertDevil",
        }
        assert set(cnt.keys()).issubset(allowed), f"Nomads: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "Nobles":
        assert cnt["StandardBearer"] <= 1, f"Nobles: StandardBearer={cnt['StandardBearer']} > 1!"
        assert cnt["RF_Herald"] <= 1, f"Nobles: RF_Herald={cnt['RF_Herald']} > 1!"
        if cnt["RF_Herald"] == 1:
            assert cnt["StandardBearer"] == 0, "Nobles: do not pair RF_Herald with StandardBearer!"
            assert cnt["RF_HeraldsBodyguard"] == 2, (
                f"Nobles: RF_Herald requires exactly 2 RF_HeraldsBodyguard, got {cnt['RF_HeraldsBodyguard']}!"
            )
        else:
            assert cnt["RF_HeraldsBodyguard"] == 0, "Nobles: RF_HeraldsBodyguard without RF_Herald!"
        assert cnt["Sergeant"] <= 1 and cnt["RF_Marshal"] <= 1, (
            f"Nobles: Sergeant={cnt['Sergeant']}, RF_Marshal={cnt['RF_Marshal']} (max 1 each)!"
        )
        n_el = cnt["Greatsword"] + cnt["RF_ManAtArms"] + cnt["RF_Fencer"]
        assert n_el / max(1, n_total) <= 0.20 + 1e-9, (
            f"Nobles: elite ratio {n_el}/{n_total} > 0.20!"
        )
        n_kn = cnt["Knight"] + cnt["Knight_champ"]
        assert n_kn <= 2, f"Nobles: Knight={n_kn} > 2!"
        assert cnt["RF_KnightAnointed"] <= 1, f"Nobles: RF_KnightAnointed={cnt['RF_KnightAnointed']} > 1!"
        assert cnt["ArmoredWardog"] <= 3, f"Nobles: ArmoredWardog={cnt['ArmoredWardog']} > 3!"
        allowed = {
            "Footman", "RF_FootmanHeavy", "Billman", "RF_BillmanHeavy",
            "Arbalester", "RF_ArbalesterHeavy",
            "StandardBearer", "RF_Herald", "RF_HeraldsBodyguard",
            "Sergeant", "RF_Marshal",
            "Greatsword", "RF_ManAtArms", "RF_Fencer",
            "Knight", "Knight_champ", "RF_KnightAnointed", "RF_Squire",
            "ArmoredWardog",
        }
        assert set(cnt.keys()).issubset(allowed), f"Nobles: disallowed units {set(cnt.keys()) - allowed}"

    elif family == "Southern":
        off_cap = min(3, max(1, starting_res // 175))
        assert cnt["Officer"] <= off_cap, f"Southern: Officer={cnt['Officer']} > {off_cap} (res={starting_res})!"
        mor_cap = min(2, starting_res // 220)
        assert cnt["Mortar"] <= mor_cap, f"Southern: Mortar={cnt['Mortar']} > {mor_cap} (res={starting_res})!"
        assert cnt["Engineer"] == 2 * cnt["Mortar"], (
            f"Southern: EVERY Mortar must pair with exactly 2 Engineers (Mortar={cnt['Mortar']}, Engineer={cnt['Engineer']})!"
        )
        allowed = {"Conscript", "ConscriptPolearm", "Gunner", "Assassin", "Officer", "Mortar", "Engineer", "Slave"}
        assert set(cnt.keys()).issubset(allowed), f"Southern: disallowed units {set(cnt.keys()) - allowed}"

    return {"family": family, "count": n_total, "cost": cost, "counts": dict(cnt)}


# ======================================================================================
# 11-Family Reforged 0.9.3 Troop-List Builders
# ======================================================================================

def _trim_to_actor_budget(troops: List[str], max_e: int, protect_fn=None) -> List[str]:
    """Trim low-priority troops if party exceeds tile/actor headroom (<= 52 total actors)."""
    if len(troops) <= max_e:
        return troops
    kept = list(troops)
    while len(kept) > max_e:
        drop_idx = None
        for i in range(len(kept) - 1, -1, -1):
            if protect_fn is None or not protect_fn(kept[i]):
                drop_idx = i
                break
        if drop_idx is None:
            break
        kept.pop(drop_idx)
    return kept


def _trim_to_cost(troops: List[str], cost_cap: int, protect_keys: Set[str]) -> List[str]:
    kept = list(troops)
    while len(kept) > 2 and estimate_party_cost(kept) > cost_cap:
        drop_idx = None
        for i in range(len(kept) - 1, -1, -1):
            if kept[i] not in protect_keys:
                drop_idx = i
                break
        if drop_idx is None:
            break
        kept.pop(drop_idx)
    return kept


def build_reforged_troop_list(
    family: str,
    res: int,
    tier: str,
    is_camp: bool,
    rng: random.Random,
    bank: ReforgedTemplateBank,
    *,
    submode: str = "",
    max_e: int = 28,
) -> Tuple[List[str], str]:
    """Generate a validated Reforged 0.9.3 troop-key list for one of the 11 enemy families."""
    r_lo, r_hi = FAMILY_RES_BOUNDS[family]
    res = max(r_lo, min(r_hi, int(res)))
    troops: List[str] = []
    chosen_sub = submode

    if family == "Barbarians":
        chosen_sub = submode or ("snow_king" if (res >= 560 or tier == "late") else "raiding_band")
        # Fixed leader/support slots respecting HardMax rules
        if res >= 480 and (tier == "late" or chosen_sub == "snow_king" or rng.random() < 0.70):
            troops.append("BarbarianChosen")  # Barbarian King (200 HP, HardMax = 1)
        n_drummer = 2 if (is_camp and res >= 720 and rng.random() < 0.25) else (1 if res >= 200 else 0)
        troops.extend(["BarbarianDrummer"] * n_drummer)
        if res >= 460:
            use_frost = (chosen_sub == "snow_king") or (rng.random() < 0.60)
            unh_key = "BarbarianUnholdFrost" if use_frost else "BarbarianUnhold"
            n_bm = 2 if res >= 660 else 1
            n_unh = min(2, n_bm)  # 1-2 Beastmasters paired with 1-2 Unholds (<= 2 total, <= 2*BM)
            troops.extend(["BarbarianBeastmaster"] * n_bm)
            troops.extend([unh_key] * n_unh)
        # Fill remaining budget with authentic frontline: Thrall / Marauder (Reaver) / Champion (Chosen 130 HP)
        # Match Reforged `barbarian_parties.nut` Cost 48-900 directly (avoid artificial half-budget cap).
        budget = min(FAMILY_COST_CAPS["Barbarians"], max(180, res))
        cur_cost = estimate_party_cost(troops)
        while cur_cost < budget and len(troops) < max_e:
            roll = rng.random()
            if res >= 420 and roll < (0.48 if res >= 640 else 0.30):
                k = "BarbarianChampion"
            elif res >= 300 or roll < 0.75:
                k = "BarbarianMarauder"  # aka BarbarianReaver
            else:
                k = "BarbarianThrall"
            if res >= 800 and k == "BarbarianThrall":
                k = "BarbarianMarauder"
            if cur_cost + REFORGED_UNIT_COST[k] > 900:
                break
            troops.append(k)
            cur_cost += REFORGED_UNIT_COST[k]
        # When headcount reaches max_e while budget remains, upgrade frontline quality in-place
        if res >= 500:
            for src_k, dst_k in (("BarbarianThrall", "BarbarianMarauder"), ("BarbarianMarauder", "BarbarianChampion")):
                delta = REFORGED_UNIT_COST[dst_k] - REFORGED_UNIT_COST[src_k]
                for idx in range(len(troops)):
                    if cur_cost + delta > budget:
                        break
                    if troops[idx] == src_k:
                        troops[idx] = dst_k
                        cur_cost += delta
        # Ensure minimum frontline presence
        if sum(1 for k in troops if k in ("BarbarianThrall", "BarbarianMarauder", "BarbarianChampion")) < 4:
            for _ in range(4):
                if len(troops) < max_e and estimate_party_cost(troops) + REFORGED_UNIT_COST["BarbarianMarauder"] <= 900:
                    troops.append("BarbarianMarauder")
        troops = _trim_to_actor_budget(
            troops, max_e,
            protect_fn=lambda k: k in ("BarbarianChosen", "BarbarianBeastmaster", "BarbarianUnhold", "BarbarianUnholdFrost", "BarbarianDrummer"),
        )
        # Re-enforce Unhold<=2*BM just in case
        troops = _trim_to_cost(troops, 900, {"BarbarianChosen", "BarbarianBeastmaster", "BarbarianUnhold", "BarbarianUnholdFrost"})

    elif family == "Beasts":
        if not chosen_sub:
            # Prefer ecosystems whose templates exist in the loaded bank (no silent fallback!)
            cands = []
            if bank.has("Unhold"):
                cands.append("Unhold")
            if bank.has("UnholdFrost"):
                cands.append("UnholdFrost")
            if bank.has("UnholdBog"):
                cands.append("UnholdBog")
            if bank.has("Hexe"):
                cands.append("HexenAndMore_unholds")
                cands.append("HexenAndMore_schrats")
                cands.append("HexenAndMore_direwolves")
                cands.append("HexenAndMore_spiders")
                cands.append("HexenAndMore_ghouls")
                cands.append("HexenAndMore_bandits")
            if bank.has("Lindwurm") and bank.has("lindwurm_tail"):
                cands.append("Lindwurm")
            if bank.has("Schrat"):
                cands.append("Schrat")
            cands.extend(["Direwolf", "Ghoul", "Hyena", "Serpent", "Spider"])
            if bank.has("SandGolem"):
                cands.append("SandGolem")
            if not cands:
                raise KeyError("Beasts: no Beast templates available in bank!")
            chosen_sub = cands[rng.randrange(len(cands))]

        assert chosen_sub in BEAST_SUBMODES, f"Unknown Beasts submode: {chosen_sub!r}"
        if chosen_sub == "Unhold":
            n = max(2, min(6, max_e, res // 80))
            troops = ["Unhold"] * n
        elif chosen_sub == "UnholdFrost":
            n = max(2, min(4, max_e, res // 110))
            troops = ["UnholdFrost"] * n
        elif chosen_sub == "UnholdBog":
            n = max(2, min(5, max_e, res // 95))
            troops = ["UnholdBog"] * n
        elif chosen_sub == "Lindwurm":
            n = max(1, min(4, max_e // 2, res // 130))
            for _ in range(n):
                troops.extend(["Lindwurm", "lindwurm_tail"])
        elif chosen_sub == "Schrat":
            n = max(2, min(5, max_e, res // 100))
            troops = ["Schrat"] * n
        elif chosen_sub == "Direwolf":
            n = max(5, min(max_e, 18, res // 30))
            n_hi = int(round(n * (0.55 if res >= 360 else 0.25))) if res >= 125 else 0
            troops = ["DirewolfHIGH"] * n_hi + ["Direwolf"] * (n - n_hi)
        elif chosen_sub == "Ghoul":
            n = max(5, min(max_e, 20, res // 28))
            has_low = bank.has("GhoulLOW")
            n_hi = int(round(n * 0.35)) if res >= 220 else 0
            n_med = int(round(n * (0.40 if has_low else 0.65)))
            n_low = max(0, n - n_hi - n_med)
            troops = ["GhoulHIGH"] * n_hi + ["Ghoul"] * n_med + (["GhoulLOW"] * n_low if has_low else ["Ghoul"] * n_low)
        elif chosen_sub == "Hyena":
            n = max(5, min(max_e, 18, res // 30))
            n_hi = int(round(n * (0.55 if res >= 360 else 0.25))) if res >= 125 else 0
            troops = ["HyenaHIGH"] * n_hi + ["Hyena"] * (n - n_hi)
        elif chosen_sub == "Serpent":
            n = max(4, min(max_e, 16, res // 36))
            troops = ["Serpent"] * n
        elif chosen_sub == "Spider":
            n = max(6, min(max_e, 22, res // 22))
            troops = ["Spider"] * n
        elif chosen_sub == "SandGolem":
            n = max(6, min(max_e, 20, res // 28))
            n_med = min(int(math.floor(n * 0.30)), max(1, res // 140)) if bank.has("SandGolemMEDIUM") else 0
            troops = ["SandGolemMEDIUM"] * n_med + ["SandGolem"] * (n - n_med)
        elif chosen_sub.startswith("HexenAndMore_"):
            escort = chosen_sub.split("_", 1)[1]
            n_hexe = 1 if res < 260 else (2 if res < 460 else min(3, rng.choice((2, 3))))
            troops = ["Hexe"] * n_hexe
            if escort == "unholds":
                unh_opts = ["Unhold"] + (["UnholdBog"] if bank.has("UnholdBog") else [])
                # 80% pure Unhold or UnholdBog, 20% mixed Unhold+UnholdBog (NO UnholdFrost!)
                if len(unh_opts) == 2 and rng.random() < 0.20:
                    n_u = max(2, min(5, res // 110))
                    troops.extend(["Unhold"] * (n_u - n_u // 2) + ["UnholdBog"] * (n_u // 2))
                else:
                    uk = unh_opts[rng.randrange(len(unh_opts))]
                    n_u = max(2, min(5, res // 110))
                    troops.extend([uk] * n_u)
                if res >= 350:
                    troops.extend(["DirewolfHIGH"] * min(3, max(0, max_e - len(troops))))
            elif escort == "schrats":
                n_s = max(2, min(5, res // 125))
                troops.extend(["Schrat"] * n_s)
                if res >= 350:
                    troops.extend(["DirewolfHIGH"] * min(3, max(0, max_e - len(troops))))
            elif escort == "direwolves":
                n_d = max(4, min(max_e - n_hexe, 12, res // 42))
                n_hi = n_d // 2 if res >= 220 else 0
                troops.extend(["DirewolfHIGH"] * n_hi + ["Direwolf"] * (n_d - n_hi))
            elif escort == "spiders":
                n_sp = max(6, min(max_e - n_hexe, 16, res // 28))
                troops.extend(["Spider"] * n_sp)
            elif escort == "ghouls":
                n_g = max(4, min(max_e - n_hexe, 12, res // 40))
                n_hi = n_g // 2 if res >= 260 else 0
                troops.extend(["GhoulHIGH"] * n_hi + ["Ghoul"] * (n_g - n_hi))
            elif escort == "bandits":
                b_pool = bank.avail(["BanditRaider", "RF_BanditRaiderTough", "RF_BanditOutlaw", "RF_BanditMarauder"])
                if not b_pool:
                    raise KeyError("HexenAndMore_bandits: missing core bandit templates!")
                n_b = max(4, min(max_e - n_hexe, 12, res // 45))
                troops.extend([b_pool[rng.randrange(len(b_pool))] for _ in range(n_b)])
            else:
                raise ValueError(f"Invalid HexenAndMore escort: {escort}")
        if chosen_sub != "Lindwurm":
            troops = _trim_to_actor_budget(
                troops, max_e, protect_fn=lambda k: k in ("Hexe", "Unhold", "UnholdBog", "Schrat")
            )
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Beasts"], {"Hexe", "Lindwurm", "lindwurm_tail"})
        if chosen_sub == "Lindwurm":
            # Keep heads and tails strictly paired even after trimming
            n_lw = min(troops.count("Lindwurm"), troops.count("lindwurm_tail"), 4, max(1, max_e // 2))
            troops = ["Lindwurm", "lindwurm_tail"] * max(1, n_lw)

    elif family == "Draugr":
        # Exact `draugr_parties.nut` 3 tiers: ALL lock RF_DraugrShaman == 1!
        if res < 360:
            chosen_sub = "Barrows"
            troops = ["RF_DraugrShaman", "RF_DraugrHuskarl"]
            n_w = rng.randint(1, 3)
            n_t = max(2, min(5, max_e - len(troops) - n_w))
            troops.extend(["RF_DraugrWarrior"] * n_w + ["RF_DraugrThrall"] * n_t)
        elif res < 650:
            chosen_sub = "Crypt"
            troops = ["RF_DraugrShaman", "RF_DraugrHero"]
            rem = max(6, min(max_e - len(troops), res // 48))
            n_h = max(1, int(round(rem * 0.28)))
            n_w = max(2, int(round(rem * 0.44)))
            n_t = max(1, rem - n_h - n_w)
            troops.extend(["RF_DraugrHuskarl"] * n_h + ["RF_DraugrWarrior"] * n_w + ["RF_DraugrThrall"] * n_t)
        else:
            chosen_sub = "Fane"
            hero_boss = "RF_DraugrHero_champ" if bank.has("RF_DraugrHero_champ") else "RF_DraugrHero"
            n_heroes = 2 if res >= 820 else 1
            troops = ["RF_DraugrShaman", hero_boss] + ["RF_DraugrHero"] * n_heroes
            rem = max(6, min(max_e - len(troops), res // 58))
            n_h = max(2, int(round(rem * 0.42)))
            n_w = max(2, int(round(rem * 0.40)))
            n_t = max(0, rem - n_h - n_w)
            troops.extend(["RF_DraugrHuskarl"] * n_h + ["RF_DraugrWarrior"] * n_w + ["RF_DraugrThrall"] * n_t)
        troops = _trim_to_actor_budget(troops, max_e, protect_fn=lambda k: k in ("RF_DraugrShaman", "RF_DraugrHero_champ", "RF_DraugrHero"))
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Draugr"], {"RF_DraugrShaman", "RF_DraugrHero_champ", "RF_DraugrHero"})

    elif family == "AncientDead":
        chosen_sub = submode or ("tomb_vampires" if (res >= 480 and rng.random() < 0.25) else "legion")
        n_priests = 2 if res >= 500 else (1 if res >= 300 else 0)
        troops.extend(["SkeletonPriest"] * n_priests)
        if res >= 420:
            # Prefer non-champ RF_SkeletonLegatus whenever present in bank
            if bank.has("RF_SkeletonLegatus"):
                leg = "RF_SkeletonLegatus_champ" if (res >= 660 and tier == "late" and bank.has("RF_SkeletonLegatus_champ") and rng.random() < 0.35) else "RF_SkeletonLegatus"
            else:
                leg = "RF_SkeletonLegatus_champ" if (res >= 560 and bank.has("RF_SkeletonLegatus_champ")) else ""
            if leg:
                troops.append(leg)
        if res >= 340 and bank.has("RF_SkeletonCenturion"):
            troops.extend(["RF_SkeletonCenturion"] * (2 if res >= 600 else 1))
        if res >= 240:
            troops.extend(["RF_SkeletonDecanus"] * min(3, 1 + (res >= 520)))
        if chosen_sub == "tomb_vampires":
            if res >= 560 and bank.has("RF_VampireLord"):
                troops.append("RF_VampireLord")
            troops.extend(["Vampire"] * (3 if res >= 600 else 2))
        rem_slots = max(4, min(max_e - len(troops), res // 42))
        n_hv = int(round(rem_slots * (0.42 if res >= 500 else 0.25)))
        n_bk = int(round(rem_slots * 0.30))
        n_fr = max(1, rem_slots - n_hv - n_bk)
        hv_k = "RF_SkeletonHeavyElite" if res >= 460 else "SkeletonHeavy"
        bk_k = "RF_SkeletonMediumElitePolearm" if res >= 420 else "SkeletonMediumPolearm"
        fr_k = "RF_SkeletonMediumElite" if res >= 440 else ("SkeletonMedium" if res >= 260 else "SkeletonLight")
        troops.extend([hv_k] * n_hv + [bk_k] * n_bk + [fr_k] * n_fr)
        troops = _trim_to_actor_budget(troops, max_e, protect_fn=lambda k: k in ("SkeletonPriest", "RF_SkeletonLegatus", "RF_SkeletonLegatus_champ"))
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["AncientDead"], {"SkeletonPriest", "RF_SkeletonLegatus", "RF_SkeletonLegatus_champ"})

    elif family == "Necromancers":
        chosen_sub = submode or ("zombie_orcs" if (res >= 380 and rng.random() < 0.28) else "necro_horde")
        n_necro = 2 if res >= 500 else 1
        troops.extend(["Necromancer"] * n_necro)
        if chosen_sub == "zombie_orcs":
            if res >= 460 and bank.has("RF_ZombieOrcWarlord"):
                troops.append("RF_ZombieOrcWarlord")
            rem = max(6, min(max_e - len(troops), res // 34))
            n_w = max(2, int(round(rem * 0.40)))
            n_b = max(1, int(round(rem * 0.25)))
            n_y = max(1, rem - n_w - n_b)
            troops.extend(["RF_ZombieOrcWarrior"] * n_w + ["RF_ZombieOrcBerserker"] * n_b + ["RF_ZombieOrcYoung"] * n_y)
        else:
            if res >= 350 and bank.has("RF_Banshee") and rng.random() < 0.65:
                troops.append("RF_Banshee")
            if res >= 320 and bank.has("RF_Hollenhund") and rng.random() < 0.50:
                troops.extend(["RF_Hollenhund"] * min(3, 1 + (res >= 500)))
            if res >= 300:
                troops.extend(["Ghost"] * min(3, 1 + (res >= 480)))
            if res >= 360 and rng.random() < 0.45:
                troops.append("GreaterFleshGolem" if res >= 480 else "LesserFleshGolem")
            rem = max(6, min(max_e - len(troops), res // 30))
            n_hero = int(round(rem * (0.28 if res >= 440 else 0.14)))
            n_kn = int(round(rem * 0.30))
            n_yeo = int(round(rem * 0.25))
            n_z = max(1, rem - n_hero - n_kn - n_yeo)
            troops.extend(["RF_ZombieHero"] * n_hero + ["ZombieKnight"] * n_kn + ["ZombieYeoman"] * n_yeo + ["Zombie"] * n_z)
        troops = _trim_to_actor_budget(troops, max_e, protect_fn=lambda k: k in ("Necromancer", "RF_Banshee", "RF_ZombieOrcWarlord"))
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Necromancers"], {"Necromancer", "RF_Banshee", "RF_ZombieOrcWarlord"})

    elif family == "Orcs":
        chosen_sub = submode or ("warlord_sea" if res >= 400 else "raiding_band")
        has_wl = res >= 400 and (chosen_sub == "warlord_sea" or rng.random() < 0.83)
        if has_wl:
            troops.append("OrcWarlord")
        rem = max(5, min(max_e - len(troops), res // 34))
        n_w = max(2 if has_wl else 0, int(round(rem * (0.48 if res >= 480 else 0.30))))
        n_b = int(round(rem * (0.26 if res >= 300 else 0.15)))
        n_y = max(1, rem - n_w - n_b)
        troops.extend(["OrcWarrior"] * n_w + ["OrcBerserker"] * n_b + ["OrcYoung"] * n_y)
        troops = _trim_to_actor_budget(troops, max_e, protect_fn=lambda k: k == "OrcWarlord")
        if "OrcWarlord" in troops and troops.count("OrcWarrior") < 2:
            need = 2 - troops.count("OrcWarrior")
            for idx in range(len(troops) - 1, -1, -1):
                if need <= 0:
                    break
                if troops[idx] not in ("OrcWarlord", "OrcWarrior"):
                    troops[idx] = "OrcWarrior"
                    need -= 1
            if need > 0 and len(troops) < max_e:
                troops.extend(["OrcWarrior"] * min(need, max_e - len(troops)))
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Orcs"], {"OrcWarlord", "OrcWarrior"})

    elif family == "Goblins":
        chosen_sub = submode or ("camp_defenders" if is_camp else "raiders")
        if res >= 275 or (is_camp and res >= 220):
            ov_k = "GoblinOverseer_champ" if (res >= 620 and is_camp and bank.has("GoblinOverseer_champ") and rng.random() < 0.30) else "GoblinOverseer"
            troops.append(ov_k)
        sh_cap = 2 if is_camp else 3
        n_sh = min(sh_cap, 1 + (res >= 420) + (0 if is_camp else int(res >= 620)))
        if res >= 235:
            troops.extend(["GoblinShaman"] * n_sh)
        rem = max(7, min(max_e - len(troops), res // 26))
        n_amb = max(2, int(round(rem * (0.34 if is_camp else 0.28))))
        n_wolf = max(0, int(round(rem * (0.18 if res >= 260 else 0.10))))
        n_sk = max(3, rem - n_amb - n_wolf)
        troops.extend(["GoblinAmbusher"] * n_amb + ["GoblinWolfrider"] * n_wolf + ["GoblinSkirmisher"] * n_sk)
        troops = _trim_to_actor_budget(troops, max_e, protect_fn=lambda k: k in ("GoblinOverseer", "GoblinOverseer_champ", "GoblinShaman"))
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Goblins"], {"GoblinOverseer", "GoblinOverseer_champ", "GoblinShaman"})

    elif family == "Brigands":
        chosen_sub = submode or ("baron_stronghold" if (is_camp and res >= 420) else "raider_company")
        if is_camp and res >= 380:
            troops.append("RF_BanditBaron")  # camp-only HardMax = 1
        n_lead = 2 if (res >= 560 and not is_camp) else (1 if res >= 260 else 0)
        troops.extend(["BanditLeader"] * n_lead)
        rem = max(6, min(max_e - len(troops), res // 30))
        tot_est = len(troops) + rem
        # Mercenary elites <= 20% strictly
        elite_pool = bank.avail(["MasterArcher", "HedgeKnight", "Swordmaster"])
        n_merc = 0
        if res >= 320 and elite_pool:
            max_merc = int(math.floor(tot_est * 0.20 + 1e-9))
            n_merc = min(max_merc, max(1, res // 220))
            for _ in range(n_merc):
                troops.append(elite_pool[rng.randrange(len(elite_pool))])
        n_rng = max(2, int(round(rem * 0.28)))
        n_fr = max(3, rem - n_merc - n_rng)
        rng_pool = bank.avail(["RF_BanditSharpshooter", "BanditMarksman"]) if res >= 360 else bank.avail(["BanditMarksman", "BanditMarksmanLOW"])
        if res >= 400:
            fr_pool = bank.avail(["RF_BanditMarauder", "RF_BanditMarauderTough", "RF_BanditHighwayman", "RF_BanditOutlaw", "RF_BanditRaiderTough"])
        elif res >= 250:
            fr_pool = bank.avail(["BanditRaider", "RF_BanditRaiderTough", "RF_BanditOutlaw", "RF_BanditPillagerTough"])
        else:
            fr_pool = bank.avail(["BanditThug", "RF_BanditThugTough", "RF_BanditPillager", "RF_BanditVandal", "BanditRaider"])
        if not rng_pool:
            raise KeyError(f"Brigands: no ranged templates available in bank for res={res}!")
        if not fr_pool:
            raise KeyError(f"Brigands: no frontline templates available in bank for res={res}!")
        troops.extend([rng_pool[rng.randrange(len(rng_pool))] for _ in range(n_rng)])
        troops.extend([fr_pool[rng.randrange(len(fr_pool))] for _ in range(n_fr)])
        if bank.has("ArmoredWardog") and res >= 250 and len(troops) < max_e and rng.random() < 0.25:
            troops.append("ArmoredWardog")
        troops = _trim_to_actor_budget(troops, max_e, protect_fn=lambda k: k in ("RF_BanditBaron", "BanditLeader"))
        # Re-check 20% elite cap after any trim
        while len(troops) > 0:
            n_m = sum(1 for k in troops if k in ("MasterArcher", "HedgeKnight", "HedgeKnight_champ", "Swordmaster"))
            if n_m / len(troops) <= 0.20 + 1e-9:
                break
            idx = next(i for i, k in enumerate(troops) if k in ("MasterArcher", "HedgeKnight", "HedgeKnight_champ", "Swordmaster"))
            troops[idx] = fr_pool[0]
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Brigands"], {"RF_BanditBaron", "BanditLeader"})

    elif family == "Nomads":
        chosen_sub = submode or ("desert_elites" if res >= 420 else "raiders")
        n_lead = 2 if res >= 540 else (1 if res >= 260 else 0)
        troops.extend(["NomadLeader"] * n_lead)
        rem = max(6, min(max_e - len(troops), res // 31))
        tot_est = len(troops) + rem
        elite_pool = bank.avail(["Executioner", "DesertStalker", "DesertDevil"])
        n_el = 0
        if res >= 350 and elite_pool:
            max_el = int(math.floor(tot_est * 0.30 + 1e-9))
            n_el = min(max_el, max(1, (res - 250) // 125))
            for _ in range(n_el):
                troops.append(elite_pool[rng.randrange(len(elite_pool))])
        n_rng = max(2, int(round(rem * 0.30)))
        n_fr = max(3, rem - n_el - n_rng)
        rng_k = "NomadArcher" if res >= 240 else "NomadSlinger"
        fr_k = "NomadOutlaw" if res >= 240 else "NomadCutthroat"
        troops.extend([rng_k] * n_rng + [fr_k] * n_fr)
        troops = _trim_to_actor_budget(troops, max_e, protect_fn=lambda k: k in ("NomadLeader", "NomadLeader_champ"))
        while len(troops) > 0:
            n_e = sum(1 for k in troops if k in ("Executioner", "DesertStalker", "DesertDevil"))
            if n_e / len(troops) <= 0.30 + 1e-9:
                break
            idx = next(i for i, k in enumerate(troops) if k in ("Executioner", "DesertStalker", "DesertDevil"))
            troops[idx] = "NomadOutlaw"
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Nomads"], {"NomadLeader", "NomadLeader_champ"})

    elif family == "Nobles":
        chosen_sub = submode or ("royal_host" if res >= 500 else "company")
        if res >= 420 and bank.has("RF_Marshal"):
            troops.append("RF_Marshal")
        elif res >= 240:
            troops.append("Sergeant")
        if res >= 480 and bank.has("RF_Herald") and bank.has("RF_HeraldsBodyguard"):
            troops.extend(["RF_Herald", "RF_HeraldsBodyguard", "RF_HeraldsBodyguard"])
        elif res >= 260:
            troops.append("StandardBearer")
        if res >= 480 and bank.has("RF_KnightAnointed"):
            troops.append("RF_KnightAnointed")
            if bank.has("RF_Squire"):
                troops.extend(["RF_Squire"] * min(2, max(0, max_e - len(troops) - 6)))
        if res >= 350:
            n_kn = 2 if res >= 600 else 1
            troops.extend(["Knight"] * n_kn)
        rem = max(6, min(max_e - len(troops), res // 33))
        tot_est = len(troops) + rem
        elite_pool = bank.avail(["Greatsword", "RF_ManAtArms", "RF_Fencer"])
        n_el = 0
        if res >= 350 and elite_pool:
            max_el = int(math.floor(tot_est * 0.20 + 1e-9))
            n_el = min(max_el, max(1, (res - 260) // 160))
            for _ in range(n_el):
                troops.append(elite_pool[rng.randrange(len(elite_pool))])
        n_dogs = min(3, 2 if (bank.has("ArmoredWardog") and res >= 420 and rng.random() < 0.30) else 0)
        troops.extend(["ArmoredWardog"] * n_dogs)
        core_rem = max(4, rem - n_el - n_dogs)
        n_fr = max(2, int(round(core_rem * 0.44)))
        n_bk = max(1, int(round(core_rem * 0.30)))
        n_rg = max(1, core_rem - n_fr - n_bk)
        fr_k = "RF_FootmanHeavy" if res >= 400 else "Footman"
        bk_k = "RF_BillmanHeavy" if res >= 400 else "Billman"
        rg_k = "RF_ArbalesterHeavy" if res >= 400 else "Arbalester"
        troops.extend([fr_k] * n_fr + [bk_k] * n_bk + [rg_k] * n_rg)
        troops = _trim_to_actor_budget(
            troops, max_e,
            protect_fn=lambda k: k in ("RF_Marshal", "Sergeant", "StandardBearer", "RF_Herald", "RF_HeraldsBodyguard", "RF_KnightAnointed", "Knight"),
        )
        while len(troops) > 0:
            n_e = sum(1 for k in troops if k in ("Greatsword", "RF_ManAtArms", "RF_Fencer"))
            if n_e / len(troops) <= 0.20 + 1e-9:
                break
            idx = next(i for i, k in enumerate(troops) if k in ("Greatsword", "RF_ManAtArms", "RF_Fencer"))
            troops[idx] = fr_k
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Nobles"], {"RF_Marshal", "Sergeant", "StandardBearer", "RF_Herald", "RF_HeraldsBodyguard", "Knight"})

    elif family == "Southern":
        chosen_sub = submode or ("mortar_battery" if res >= 440 else "regiment")
        off_cap = min(3, max(1, res // 175))
        n_off = min(off_cap, 2 if res >= 420 else 1) if res >= 260 else 0
        troops.extend(["Officer"] * n_off)
        mor_cap = min(2, res // 220)
        n_mor = 0
        if res >= 280 and (is_camp or chosen_sub == "mortar_battery" or rng.random() < 0.55):
            n_mor = min(mor_cap, 2 if (res >= 500 and max_e >= 13) else 1)
            troops.extend(["Mortar"] * n_mor)
            troops.extend(["Engineer"] * (2 * n_mor))  # Exact Reforged pairing: 2 Engineers per Mortar!
        n_as = min(3, 1 + (res >= 420) + (res >= 620)) if res >= 240 else 0
        troops.extend(["Assassin"] * n_as)
        rem = max(5, min(max_e - len(troops), res // 30))
        n_gun = max(1, int(round(rem * (0.28 if res >= 300 else 0.16))))
        n_bk = max(1, int(round(rem * 0.26)))
        n_fr = max(2, rem - n_gun - n_bk)
        troops.extend(["Gunner"] * n_gun + ["ConscriptPolearm"] * n_bk + ["Conscript"] * n_fr)
        if res >= 300 and bank.has("Slave") and rng.random() < 0.10:
            n_sl = min(3, max(0, max_e - len(troops)))
            troops.extend(["Slave"] * n_sl)
        troops = _trim_to_actor_budget(troops, max_e, protect_fn=lambda k: k in ("Officer", "Mortar", "Engineer"))
        troops = _trim_to_cost(troops, FAMILY_COST_CAPS["Southern"], {"Officer", "Mortar", "Engineer"})

    else:
        raise ValueError(f"Unsupported family: {family!r}")

    validate_reforged_party(family, troops, res, is_camp)
    return troops, chosen_sub


# ======================================================================================
# 7 Canonical Player Doctrines (D0..D6, exact Gen 92 §3 Step 1.1A priority rules)
# ======================================================================================

_NIMBLE_PERKS = {"perk.nimble", "perk.dodge", "perk.relentless", "perk.overwhelm"}


def _has_nimble_tag(a: dict) -> bool:
    return bool(set(a.get("perks", [])) & _NIMBLE_PERKS)


def _has_spearwall_tag(a: dict) -> bool:
    has_sw_skill = any(str(s.get("id", "")) == "actives.spearwall" for s in a.get("skills", []))
    its = a.get("items") or {}
    off = its.get("off") or {}
    return has_sw_skill and bool(off.get("isShield", False))


def _is_pale_sovereign_roster(p_actors: Sequence[dict]) -> bool:
    for a in p_actors:
        fl = a.get("flags", [])
        efs = a.get("effects", [])
        if "isChief" in fl or "racial.pale_ghost" in efs or "bgp_necro_minion" in fl:
            return True
        if "pale" in str(a.get("cls", "")).lower():
            return True
    return False


def classify_player_doctrine_py(p_actors: Sequence[dict]) -> Tuple[int, str]:
    """Deterministic O(1) Python mirror of Gen 92 §3 Step 1.1A priority classifier."""
    n = len(p_actors)
    if _is_pale_sovereign_roster(p_actors):
        return 0, "PaleSovereign"
    if n <= 9:
        return 1, "LoneWolfElite"
    n_nimble = sum(1 for a in p_actors if _has_nimble_tag(a))
    if n_nimble * 2 >= n:
        return 2, "GladiatorsNimble"
    if n >= 14:
        return 3, "PeasantSwarm"
    n_sw = sum(1 for a in p_actors if _has_spearwall_tag(a))
    if n_sw >= 2:
        return 4, "SpearwallPhalanx"
    n_rng = sum(1 for a in p_actors if _is_ranged_actor(a))
    if n_rng >= 3:
        return 5, "GunlineCrossbow"
    return 6, "HeavyMeleeVanguard"


def _strip_nimble_tags_to_bf(a: dict) -> None:
    """Ensure non-Nimble doctrines (`D3..D6`) stay cleanly below 50% Nimble/Dodge/Relentless/Overwhelm."""
    pks = [p for p in a.get("perks", []) if p not in _NIMBLE_PERKS]
    if "perk.battle_forged" not in pks:
        pks.append("perk.battle_forged")
    if "perk.colossus" not in pks:
        pks.append("perk.colossus")
    a["perks"] = pks
    a["nimbleMult"] = 1.0


def _equip_handgonne_from_bank(a: dict, bank: ReforgedTemplateBank, rng: random.Random) -> None:
    """Equip a backline Handgonner using exact live Reforged `Gunner` weapon/ammo/skill specs."""
    gunner = bank.resolve("Gunner", rng)
    g_its = gunner.get("items") or {}
    its = a.setdefault("items", {})
    its["main"] = copy.deepcopy(g_its["main"])
    its["off"] = None
    its["ammo"] = copy.deepcopy(g_its["ammo"])
    if isinstance(its.get("ammo"), dict):
        its["ammo"]["ammo"] = max(3, int(its["ammo"].get("ammoMax", 5)))
    bp = a.setdefault("baseProps", {})
    pr = a.setdefault("props", {})
    bp["rsk"] = max(80, int(bp.get("rsk", 68)))
    pr["rsk"] = max(80, int(pr.get("rsk", 68)))
    pks = a.setdefault("perks", [])
    for pk in ("perk.mastery.crossbow", "perk.rf_through_the_ranks", "perk.fearsome"):
        if pk not in pks:
            pks.append(pk)
    kept_skills = [s for s in a.get("skills", []) if str(s.get("id", "")) not in WEAPON_SKILL_IDS and str(s.get("id", "")) != "actives.fire_handgonne"]
    gun_skills = [copy.deepcopy(s) for s in gunner.get("skills", []) if str(s.get("id", "")) in ("actives.fire_handgonne", "actives.rf_take_aim")]
    a["skills"] = gun_skills + kept_skills
    _recompute_actor_derived_props(a)


def _swap_to_melee_2h(a: dict, w_fn, mastery_perk: str) -> None:
    its = a.setdefault("items", {})
    its["main"] = w_fn()
    its["off"] = None
    its["ammo"] = None
    pks = [p for p in a.get("perks", []) if p not in _NIMBLE_PERKS]
    for pk in ("perk.battle_forged", "perk.colossus", "perk.berserk", mastery_perk):
        if pk not in pks:
            pks.append(pk)
    a["perks"] = pks
    a["nimbleMult"] = 1.0
    kept_skills = [s for s in a.get("skills", []) if str(s.get("id", "")) not in WEAPON_SKILL_IDS and str(s.get("id", "")) != "actives.fire_handgonne"]
    mn = its["main"]
    wtypes = mn.get("wepTypes", [])
    sid = (
        "actives.smite" if "Hammer" in wtypes
        else ("actives.cudgel" if "Mace" in wtypes
              else ("actives.split_man" if "Axe" in wtypes else "actives.split"))
    )
    a["skills"] = [_make_skill(sid, 6, 15, 1, 1, 1, dir_mult=0.25, hit_b=0)] + kept_skills
    _recompute_actor_derived_props(a)


def _enforce_non_nimble_ratio(p_actors: List[dict], max_ratio: float = 0.45) -> None:
    """Convert excess Nimble-tagged bros to BF until nimble ratio is strictly below `max_ratio`."""
    n = len(p_actors)
    cap = int(math.floor(n * max_ratio))
    nimble_idxs = [i for i, a in enumerate(p_actors) if _has_nimble_tag(a)]
    # Keep ranged/bannermen nimble first if within cap; convert frontliners first
    nimble_idxs.sort(key=lambda i: (1 if _is_ranged_actor(p_actors[i]) or _is_banner_actor(p_actors[i]) else 0, -int(p_actors[i]["x"])))
    for i in nimble_idxs[: max(0, len(nimble_idxs) - cap)]:
        _strip_nimble_tags_to_bf(p_actors[i])


def _build_doctrine_roster(
    doctrine: str,
    tier: str,
    p_tiles: List[Tuple[int, int]],
    pale_tmpls: Dict[str, dict],
    bank: ReforgedTemplateBank,
    rng: random.Random,
    variant: int,
) -> Tuple[List[dict], dict, int, int, int, int]:
    """Build player roster matching exact Gen 92 `D0..D6` doctrine rules & single-armor invariant."""
    assert doctrine in SEVEN_DOCTRINES, f"Unknown doctrine: {doctrine!r}"
    templates: dict = {}
    oath = 0
    corpse_pool = 0

    if doctrine == "PaleSovereign":
        if tier == "early":
            p_actors, templates, oath = place_pale_roster(pale_tmpls["early"], p_tiles, scale_mid=False)
        else:
            use_scourge = (variant % 2 == 1)
            src_p = pale_tmpls["scourge" if use_scourge else "champ"]
            p_actors, templates, oath = place_pale_roster(src_p, p_tiles, scale_mid=(tier == "mid"))
            p_actors = _ensure_pale_bannerman(p_actors, tier, p_tiles)
            corpse_pool = (0, 2, 6, 11, 14)[variant % 5] if use_scourge else 0
        free_skel, free_zomb = _apply_player_drift_rules(p_actors, "PaleSovereign", tier, oath, variant)
        _sanitize_human_armor_and_morale(p_actors)
        did, dname = classify_player_doctrine_py(p_actors)
        assert dname == doctrine, f"Doctrine mismatch: built {dname} != {doctrine}"
        return p_actors, templates, oath, corpse_pool, free_skel, free_zomb

    if doctrine == "LoneWolfElite":
        if tier == "early":
            p_actors = build_lone_wolf_roster("early", p_tiles)  # 4-5 elite bros
        elif tier == "mid":
            p_actors = build_lone_wolf_roster("mid", p_tiles)[:7]
        else:
            # Strictly <= 9 elite knights!
            base9 = build_living_b_midlate_12(p_tiles[:12])[:9]
            lw_src = build_lone_wolf_roster("mid", p_tiles)[0]
            base9[0] = copy.deepcopy(lw_src)
            base9[0]["id"] = 0
            base9[0]["slot"] = 0
            base9[0]["x"], base9[0]["y"] = p_tiles[0]
            for j in range(1, 5):
                _adjust_built_actor(base9[j], j, p_tiles[j], hp_add=8, msk_add=5, mdef_add=4, arm_scale=1.10)
            p_actors = base9
            _ensure_inspiring_bannerman_2nd_row(p_actors)
        assert len(p_actors) <= 9, f"LoneWolfElite must have <= 9 bros, got {len(p_actors)}"

    elif doctrine == "GladiatorsNimble":
        # Strictly 10-12 brothers with >= 50% Nimble/Dodge/Relentless/Overwhelm!
        base12 = build_living_b_glad_elite_12(p_tiles[:12])
        if tier == "early":
            p_actors = [_adjust_built_actor(a, i, p_tiles[i], hp_add=-12, msk_add=-14, mdef_add=-8, arm_scale=0.65) for i, a in enumerate(base12[:10])]
        elif tier == "mid":
            p_actors = [_adjust_built_actor(a, i, p_tiles[i], hp_add=-4, msk_add=-5, mdef_add=-3, arm_scale=0.88) for i, a in enumerate(base12[:11])]
        else:
            p_actors = base12
        _ensure_inspiring_bannerman_2nd_row(p_actors)
        # Guarantee strictly >= 60% Nimble/Dodge/Relentless/Overwhelm
        need = int(math.ceil(len(p_actors) * 0.60))
        cur = sum(1 for a in p_actors if _has_nimble_tag(a))
        for a in p_actors:
            if cur >= need:
                break
            if not _has_nimble_tag(a):
                pks = a.setdefault("perks", [])
                for pk in ("perk.nimble", "perk.dodge", "perk.relentless", "perk.overwhelm"):
                    if pk not in pks:
                        pks.append(pk)
                a["nimbleMult"] = 0.50
                cur += 1

    elif doctrine == "PeasantSwarm":
        # Strictly >= 14 brothers, < 50% Nimble/Dodge/Relentless/Overwhelm
        if tier == "early":
            base12 = build_peasant_roster("early", p_tiles[:12])
            extra2 = [
                _build_actor(
                    12, "P", "MilitiaSp5", "player", p_tiles[12],
                    hp=68, fat_max=104, msk=56, rsk=30, mdef=10, rdef=5, brav=46, init=100,
                    body_cond=100, head_cond=85, body_stam=-10, head_stam=-4,
                    main=_w_militia_spear(), off=_sh_wooden(), ammo=None, bag=[],
                    perks=["perk.colossus", "perk.fast_adaption"],
                ),
                _build_actor(
                    13, "P", "MilitiaFork3", "player", p_tiles[13],
                    hp=64, fat_max=102, msk=60, rsk=34, mdef=7, rdef=5, brav=46, init=104,
                    body_cond=85, head_cond=75, body_stam=-8, head_stam=-3,
                    main=_w_pitchfork(), off=None, ammo=None, bag=[],
                    perks=["perk.colossus", "perk.fast_adaption"],
                ),
            ]
            p_actors = base12 + extra2
        elif tier == "mid":
            p_actors = build_peasant_roster("mid", p_tiles[:16])
        else:
            p_actors = build_peasant_roster("late", p_tiles[:16])
        _ensure_inspiring_bannerman_2nd_row(p_actors)
        _enforce_non_nimble_ratio(p_actors, max_ratio=0.40)

    elif doctrine == "SpearwallPhalanx":
        # 10-12 bros, < 50% Nimble, >= 2 Spearwall+Shield bros + polearms + +3 AP Bannerman
        if tier == "early":
            p_actors = build_mercenaries_roster("mid", p_tiles[:12])[:10]
            p_actors = [_adjust_built_actor(a, i, p_tiles[i], hp_add=-8, msk_add=-10, mdef_add=-6, arm_scale=0.68) for i, a in enumerate(p_actors)]
        elif tier == "mid":
            p_actors = build_mercenaries_roster("mid", p_tiles[:12])
        else:
            p_actors = build_mercenaries_roster("late", p_tiles[:12])
        _ensure_inspiring_bannerman_2nd_row(p_actors)
        _equip_front_flank_spearwall_bros(p_actors, n_spears=3 if tier != "early" else 2, shield_kind="mixed", include_center=True)
        _enforce_non_nimble_ratio(p_actors, max_ratio=0.40)

    elif doctrine == "GunlineCrossbow":
        # 10-12 bros, < 50% Nimble, <= 1 Spearwall, >= 3 pure ranged/handgonne/xbow/bow/thrower
        if tier == "early":
            p_actors = build_mercenaries_roster("mid", p_tiles[:12])[:10]
            p_actors = [_adjust_built_actor(a, i, p_tiles[i], hp_add=-8, msk_add=-10, mdef_add=-6, arm_scale=0.68) for i, a in enumerate(p_actors)]
        elif tier == "mid":
            p_actors = build_mercenaries_roster("mid", p_tiles[:12])
        else:
            p_actors = build_mercenaries_roster("late", p_tiles[:12])
        _ensure_inspiring_bannerman_2nd_row(p_actors)
        # Keep at most 1 Spearwall unit (swap excess shield-spears to sword-shield)
        sw_seen = 0
        for a in p_actors:
            if _has_spearwall_tag(a):
                sw_seen += 1
                if sw_seen > 1:
                    a["items"]["main"] = _w_noble_sword()
                    a["skills"] = [_make_skill("actives.slash", 4, 10, 1, 1, 1, dir_mult=0.20, hit_b=10)] + [
                        s for s in a.get("skills", []) if str(s.get("id", "")) not in ("actives.spearwall", "actives.thrust")
                    ]
                    _recompute_actor_derived_props(a)
        target_ranged = 3 if tier == "early" else (4 if tier == "mid" else 5)
        cur_r = sum(1 for a in p_actors if _is_ranged_actor(a))
        back_cands = [a for a in p_actors if not _is_ranged_actor(a) and not _is_banner_actor(a) and not _has_spearwall_tag(a)]
        back_cands.sort(key=lambda a: int(a["x"]))
        for idx, a in enumerate(back_cands[: max(0, target_ranged - cur_r)]):
            if tier != "early" and idx % 2 == 0 and bank.has("Gunner"):
                _equip_handgonne_from_bank(a, bank, rng)
            else:
                _equip_heavy_xbow(a)
        # Upgrade at least 1 mid/late ranged bro to authentic Handgonner if none yet
        if tier != "early" and bank.has("Gunner") and not any((a.get("items", {}).get("main") or {}).get("isFirearm") for a in p_actors):
            r_list = [a for a in p_actors if _is_ranged_actor(a)]
            if r_list:
                _equip_handgonne_from_bank(r_list[0], bank, rng)
        _enforce_non_nimble_ratio(p_actors, max_ratio=0.40)

    else:  # HeavyMeleeVanguard (D6)
        # 10-12 bros, < 50% Nimble, <= 1 Spearwall, <= 2 ranged (heavy BF melee vanguard + Bannerman)
        if tier == "early":
            p_actors = build_davkul_roster("mid", p_tiles[:12])[:10]
            p_actors = [_adjust_built_actor(a, i, p_tiles[i], hp_add=-6, msk_add=-8, mdef_add=-5, arm_scale=0.72) for i, a in enumerate(p_actors)]
        elif tier == "mid":
            p_actors = build_davkul_roster("mid", p_tiles[:12])
        else:
            p_actors = build_davkul_roster("late", p_tiles[:12])
        _ensure_inspiring_bannerman_2nd_row(p_actors)
        # Strip excess ranged -> heavy 2H melee vanguard
        w_cycle = [(_w_2h_hammer, "perk.mastery.hammer"), (_w_2h_flanged_mace, "perk.mastery.mace"), (_w_greataxe, "perk.mastery.axe"), (_w_greatsword, "perk.mastery.sword")]
        r_kept = 0
        for wi, a in enumerate(p_actors):
            if _is_ranged_actor(a):
                if r_kept < 1:
                    r_kept += 1
                else:
                    w_fn, mk = w_cycle[wi % len(w_cycle)]
                    _swap_to_melee_2h(a, w_fn, mk)
        # Keep <= 1 Spearwall unit
        sw_seen = 0
        for a in p_actors:
            if _has_spearwall_tag(a):
                sw_seen += 1
                if sw_seen > 1:
                    a["items"]["main"] = _w_noble_sword()
                    a["skills"] = [_make_skill("actives.slash", 4, 10, 1, 1, 1, dir_mult=0.20, hit_b=10)] + [
                        s for s in a.get("skills", []) if str(s.get("id", "")) not in ("actives.spearwall", "actives.thrust")
                    ]
                    _recompute_actor_derived_props(a)
        _enforce_non_nimble_ratio(p_actors, max_ratio=0.40)

    free_skel, free_zomb = _apply_player_drift_rules(p_actors, doctrine, tier, oath, variant)
    _sanitize_human_armor_and_morale(p_actors)

    did, dname = classify_player_doctrine_py(p_actors)
    assert dname == doctrine, f"Doctrine classifier mismatch: generated {dname} (id={did}) != requested {doctrine}!"
    return p_actors, templates, oath, corpse_pool, free_skel, free_zomb


# ======================================================================================
# Map & Snapshot Builder
# ======================================================================================

def _place_enemy_actors_with_tails(
    troops: Sequence[str],
    e_tiles: Sequence[Tuple[int, int]],
    smap: dict,
    start_uid: int,
    bank: ReforgedTemplateBank,
    rng: random.Random,
    champ_mod: int = 0,
) -> List[dict]:
    """Instantiate actors strictly from `bank.resolve`, keeping Lindwurm heads & tails adjacent."""
    w, h = int(smap["width"]), int(smap["height"])
    blocked = {(int(r[0]), int(r[1])) for r in smap["tiles"] if int(r[5]) != 0}
    used: Set[Tuple[int, int]] = set()
    tile_cursor = 0

    def _next_free_tile() -> Tuple[int, int]:
        nonlocal tile_cursor
        while tile_cursor < len(e_tiles):
            xy = e_tiles[tile_cursor]
            tile_cursor += 1
            if xy not in used and xy not in blocked:
                used.add(xy)
                return xy
        raise RuntimeError(f"Ran out of enemy deployment tiles (placed={len(used)}, needed={len(troops)})!")

    out: List[dict] = []
    i = 0
    while i < len(troops):
        tk = troops[i]
        proto = bank.resolve(tk, rng)
        xy = _next_free_tile()
        actor = _clone_enemy_g88(proto, start_uid + len(out), xy)
        out.append(actor)

        # Pair Lindwurm head immediately with its adjacent tail if next key is `lindwurm_tail`
        if _normalize_troop_key(tk) == "Lindwurm" and (i + 1) < len(troops) and troops[i + 1] == "lindwurm_tail":
            tail_proto = bank.resolve("lindwurm_tail", rng)
            nbs = [nb for nb in _hex_neighbors(xy[0], xy[1], w, h) if nb not in used and nb not in blocked]
            if nbs:
                nbs.sort(key=lambda nb: (-nb[0], abs(nb[1] - xy[1])))
                t_xy = nbs[0]
                used.add(t_xy)
            else:
                t_xy = _next_free_tile()
            out.append(_clone_enemy_g88(tail_proto, start_uid + len(out), t_xy))
            i += 2
            continue
        i += 1

    # Optional legal Champion promotion modifier (for calibration at top of legal resource range)
    if champ_mod > 0:
        elig = [
            a for a in out
            if "racial.champion" not in a.get("effects", [])
            and str(a.get("cls", "")).lower()
            not in (
                "lindwurm_tail", "mortar", "engineer", "hexe", "necromancer", "skeleton_priest",
                "wardog", "armored_wardog", "warhound", "slave",
            )
        ]
        # Prefer elites/leaders/tough units
        elig.sort(key=lambda a: -int(a.get("hpMax", 0)))
        for a in elig[: min(champ_mod, len(elig))]:
            _promote_champion(a)

    # Audit zero Crusaders & zero living human enemy double armor
    for a in out:
        assert not a.get("isCrus") and not _is_crusader_name(str(a.get("cls", ""))), f"FORBIDDEN Crusader actor spawned: {a.get('cls')}"
        fl = a.get("flags", [])
        if "human" in fl and "undead" not in fl and "beast" not in fl:
            bp = a.get("baseProps", {})
            its = a.get("items", {})
            if int(bp.get("bodyArm", 0)) > 0 and int((its.get("body") or {}).get("cond", 0)) > 0:
                bp["bodyArm"] = 0
                bp["bodyArmMax"] = 0
            if int(bp.get("headArm", 0)) > 0 and int((its.get("head") or {}).get("cond", 0)) > 0:
                bp["headArm"] = 0
                bp["headArmMax"] = 0
            if int(a.get("morale", 3)) < 3:
                a["morale"] = 3
                a["maxMorale"] = max(4, int(a.get("maxMorale", 4)))

    return out


def build_g92_battle_snapshot(
    family: str,
    doctrine: str,
    res: int,
    tier: str,
    terrain: str,
    is_camp: int,
    rng: random.Random,
    seed: int,
    *,
    bank: Optional[ReforgedTemplateBank] = None,
    submode: str = "",
    champ_mod: int = 0,
    key_override: str = "",
    split_tag: str = "g92",
    proto_seeds: Tuple[int, ...] = HOLDOUT_SEEDS,
) -> dict:
    """Build one fully validated Reforged 0.9.3 Gen 92 battle snapshot."""
    assert family in ELEVEN_FAMILIES, f"Invalid/forbidden family: {family!r}"
    assert doctrine in SEVEN_DOCTRINES, f"Invalid doctrine: {doctrine!r}"
    assert tier in ("early", "mid", "late"), f"Invalid tier: {tier!r}"
    assert terrain in SUPPORTED_TERRAINS, f"Unsupported terrain: {terrain!r}"

    if bank is None:
        bank = get_default_bank(require_gen92=False)

    is_camp_bool = bool(is_camp) or (terrain == "camp_fort")
    pale_tmpls = _cached_pale_player_templates(tuple(proto_seeds)) if doctrine == "PaleSovereign" else {}

    # Generate map
    topo_stats: Optional[dict] = None
    if terrain == "camp_fort":
        camp_arch = FAMILY_CAMP_ARCH[family]
        smap, tname, (cx, cy), radius, topo_stats = _gen_camp_fort_map(rng, camp_arch, tier, width=28, height=22)
        p_tiles = _pick_camp_player_tiles(smap, 18, rng, cy=cy, front_width=6)
        reach = _bfs_reachable(smap, [p_tiles[0]])
        e_tiles = _pick_camp_enemy_tiles(smap, cx, cy, radius, 34, rng, reach)
    else:
        if terrain == "snow_deep":
            smap, tname = _gen_g885_map(rng, "snow", adverse_mode="deep_snow", width=28, height=22)
        elif terrain == "swamp_assault":
            smap, tname = _gen_g885_map(rng, "plains", adverse_mode="swamp_assault", width=28, height=22)
        elif terrain == "hills":
            smap, tname = _gen_g885_map(rng, "hills", adverse_mode="normal", width=28, height=22)
        elif terrain == "desert":
            smap, tname = _gen_g885_map(rng, "desert", adverse_mode="normal", width=28, height=22)
        else:
            smap, tname = _gen_g885_map(rng, "plains", adverse_mode="normal", width=28, height=22)
        cy = smap["height"] // 2
        p_tiles = _pick_two_row_player_tiles(smap, 18, rng, cy=cy, x_front=9, front_width=6)
        e_tiles = _pick_tiles_wide(smap, "E", 34, rng)

    # Build player side
    p_actors, templates, oath, corpse_pool, free_skel, free_zomb = _build_doctrine_roster(
        doctrine, tier, p_tiles, pale_tmpls, bank, rng, variant=int(seed) % 97
    )

    # Keep initial total actors <= 30 (inside TensorRT N<=32 fast bucket with summon headroom)
    max_e = min(len(e_tiles), 18, max(8, 30 - len(p_actors)))
    troops, chosen_sub = build_reforged_troop_list(
        family, res, tier, is_camp_bool, rng, bank, submode=submode, max_e=max_e
    )
    e_actors = _place_enemy_actors_with_tails(
        troops, e_tiles, smap, len(p_actors), bank, rng, champ_mod=champ_mod
    )

    # Final hard invariants
    assert len(e_actors) <= 18 and len(p_actors) + len(e_actors) <= 32, (
        f"Actor cap exceeded (target N<=32): {len(p_actors)}+{len(e_actors)} > 32!"
    )
    val_info = validate_reforged_party(family, troops, res, is_camp_bool)

    key = key_override or f"{split_tag}_{family}_{doctrine}_{tier}_{terrain}_r{res}_s{seed}"
    snap = {
        "key": key,
        "kind": f"g92_{split_tag}",
        "split": split_tag,
        "origin": doctrine,
        "doctrine": doctrine,
        "doctrine_id": DOCTRINE_TO_ID[doctrine],
        "campaign": f"G92_{family}_{doctrine}_{tier}",
        "formation": f"{doctrine}_{tier}",
        "enemy_family": family,
        "enemy_submode": chosen_sub,
        "isCamp": 1 if is_camp_bool else 0,
        "isAmbush": 0,
        "starting_resources": int(res),
        "estimated_cost": int(val_info["cost"]),
        "champ_mod": int(champ_mod),
        "reforged_validated": True,
        "is_lethal_camp": bool(is_camp_bool or tier == "late"),
        "terrain": tname,
        "difficulty": tier,
        "opponent_policy": "EBC_92",
        "is_mirror": False,
        "camp": f"G92_{family}_{chosen_sub or 'std'}_r{res}",
        "seed": int(seed),
        "oath": int(oath),
        "corpsePool": int(corpse_pool),
        "templates": templates,
        "map": smap,
        "actors": p_actors + e_actors,
    }
    if free_skel > 0:
        snap["freeSkel"] = int(free_skel)
    if free_zomb > 0:
        snap["freeZomb"] = int(free_zomb)
    if topo_stats is not None:
        snap["fort_topology"] = topo_stats
    return snap


# ======================================================================================
# Self-Test (11 x 7 x 2 = 154 parties)
# ======================================================================================

def smoke_test_spawner(require_gen92: bool = False) -> dict:
    """Generate and validate 154 battles (11 families x 7 doctrines x 2 slots) verifying 0 violations & 0 Crusaders."""
    bank = load_reforged_template_bank(require_gen92=require_gen92)
    print(
        f"[smoke_test_spawner] Loaded bank: gen92_loaded={bank.gen92_loaded} | "
        f"by_troop_key={len(bank.by_troop_key)} | variants={len(bank.variants_by_troop_key)}",
        flush=True,
    )
    n_ok = 0
    da_v = 0
    e_da_v = 0
    mor_v = 0
    fam_costs: Dict[str, List[int]] = {f: [] for f in ELEVEN_FAMILIES}
    doc_cnt: Counter = Counter()

    for fi, fam in enumerate(ELEVEN_FAMILIES):
        r_lo, r_hi = FAMILY_RES_BOUNDS[fam]
        for di, doc in enumerate(SEVEN_DOCTRINES):
            for slot in (0, 1):
                sd = 9200000 + fi * 100 + di * 10 + slot
                rng = random.Random(int(hashlib.sha256(f"selftest:{fam}:{doc}:{slot}:{sd}".encode()).hexdigest()[:8], 16))
                res = int(round(r_lo + (r_hi - r_lo) * (0.45 if slot == 0 else 0.78)))
                tier = "mid" if slot == 0 else "late"
                terrain = FAMILY_DEFAULT_TERRAIN_A[fam] if slot == 0 else FAMILY_DEFAULT_TERRAIN_B[fam]
                is_camp = 1 if (slot == 1 and terrain == "camp_fort") else 0
                snap = build_g92_battle_snapshot(
                    fam, doc, res, tier, terrain, is_camp, rng, sd,
                    bank=bank, split_tag="selftest", proto_seeds=TRAIN_SEEDS,
                )
                assert snap["reforged_validated"] is True
                assert snap["isAmbush"] == 0
                assert snap["doctrine"] == doc
                assert snap["origin"] == doc
                fam_costs[fam].append(int(snap["estimated_cost"]))
                doc_cnt[doc] += 1
                for a in snap["actors"]:
                    assert not a.get("isCrus") and not _is_crusader_name(str(a.get("cls", "")))
                    fl = a.get("flags", [])
                    is_human = ("human" in fl) and ("undead" not in fl) and ("beast" not in fl)
                    if is_human:
                        bp = a.get("baseProps", {})
                        its = a.get("items", {})
                        if int(bp.get("bodyArm", 0)) > 0 and int((its.get("body") or {}).get("cond", 0)) > 0:
                            if a.get("side") == "P":
                                da_v += 1
                            else:
                                e_da_v += 1
                        if a.get("side") == "P" and int(a.get("morale", 0)) < 3:
                            mor_v += 1
                n_ok += 1

    assert n_ok == 154, f"Expected 154 validated parties, got {n_ok}!"
    assert da_v == 0 and e_da_v == 0 and mor_v == 0, f"Invariant failure: da_v={da_v}, e_da_v={e_da_v}, mor_v={mor_v}"
    print(f"[smoke_test_spawner] PASS: {n_ok}/154 parties validated | 0 violations | 0 Crusaders | da_v=0 e_da_v=0 mor_v=0", flush=True)
    for fam in ELEVEN_FAMILIES:
        cs = fam_costs[fam]
        print(f"  {fam:<14} n={len(cs):2d} cost=[{min(cs):3d}..{max(cs):3d}] (cap={FAMILY_COST_CAPS[fam]})", flush=True)
    print(f"  doctrines: {dict(doc_cnt)}", flush=True)
    return {"ok": n_ok, "gen92_loaded": bank.gen92_loaded, "da_v": da_v, "e_da_v": e_da_v, "mor_v": mor_v}


def main() -> None:
    ap = argparse.ArgumentParser(description="Reforged 0.9.3 compliant 11-family spawner (Gen 92)")
    ap.add_argument("--self-test", action="store_true", help="Generate and validate 154 parties (11 x 7 x 2)")
    ap.add_argument("--require-gen92", action="store_true", help="Fail loudly if gen92_reforged_enemy_templates.json is absent")
    args = ap.parse_args()
    if args.self_test:
        smoke_test_spawner(require_gen92=args.require_gen92)
    else:
        ap.print_help()


if __name__ == "__main__":
    main()
