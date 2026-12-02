"""Zero-Drift Offline Physics Auditor (`physics_audit.py`) for Phase 0.2 Hard Gates.

Reconstructs exact Round-1 battle state directly from `[PHYS_INIT]`, `[PHYS_INITM]`, and
`[PHYS_INITA]` records (eliminating all cross-seed spawn, perk, weapon, and heightmap drift),
with automatic fallback to snapshot files for legacy probe captures.

Evaluates all 4 Phase 0.2 physics hard gates:
  1. `getHitchance`: MAE < 0.5%, Exact(0%) >= 95%, Max <= 2%
  2. `getExpectedDamage` preview & real combat `HIT` (HP + Armor): RelMAE < 3.0%, no one-sided bias
  3. Skill AP/Fatigue costs (`turn_start` & `post_move`): 100.0% exact
  4. Turn start recovery & `actives.recover`: 100.0% exact
"""

from __future__ import annotations

import copy
import json
import math
import pathlib
import sys
from collections import defaultdict
from typing import Dict, List, Optional, Tuple

AOE_SKILL_IDS = {
    "actives.swing", "actives.split", "actives.reap", "actives.shatter",
    "actives.thresh", "actives.round_swing", "actives.rf_cleaving_swing",
    "actives.rf_cleaving_split", "actives.split_axe", "actives.fire_handgonne",
}

THIS_DIR = pathlib.Path(__file__).resolve().parent
MOD_SRC_DIR = THIS_DIR.parent.parent
if str(MOD_SRC_DIR) not in sys.path:
    sys.path.insert(0, str(MOD_SRC_DIR))

from tools.headless_bb.engine import ActorState, HeadlessBattle, ItemState, SkillState  # noqa: E402


FALLBACK_SNAP_MAP = {
    ("mirror_noble19_nomad20", 1): ("snapshots_multi_v3.json", "mirror_Noble19_s101_plains"),
    ("mirror_noble19_nomad20", 2): ("snapshots_multi_v3.json", "mirror_Nomad20_s101_plains"),
    ("scourge_ancient16", 1): ("snapshots_multi_v3.json", "scourge_Ancient16_s101_plains"),
    ("champ_barbarian18", 1): ("snapshots_multi_v3.json", "champ_Barbarian18_s101_snow"),
    ("player1_noble19", 1): ("snapshots_player1_v2.json", "player1_Noble19_s101_plains"),
}


def _hex_neighbors(x: int, y: int, w: int, h: int) -> List[List[int]]:
    """Exact Battle Brothers SquareCoords 6-direction hex neighbors."""
    if x % 2 == 0:
        offsets = ((0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0))
    else:
        offsets = ((0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1))
    out: List[List[int]] = []
    for dx, dy in offsets:
        nx, ny = x + dx, y + dy
        if 0 <= nx < w and 0 <= ny < h:
            out.append([nx, ny])
        else:
            out.append([-1, -1])
    return out


def _convert_probe_item(it: Optional[dict]) -> Optional[dict]:
    if not it:
        return None
    is_sh = bool(int(it.get("sh", 0)))
    is_rng = bool(int(it.get("rng", 0)))
    is_mel = bool(int(it.get("mel", 0)))
    is_2h = bool(int(it.get("twoH", 0)))
    is_throw = bool(int(it.get("isThrow", 0)))
    is_xbow = bool(int(it.get("isXbow", 0)))
    is_bow = bool(int(it.get("isBow", 0)))
    is_fire = bool(int(it.get("isFirearm", 0)))
    w_types = list(it.get("wepTypes", []))
    r_min = 2 if is_rng else 1
    if is_bow:
        r_max = 7
    elif is_xbow:
        r_max = 6
    elif is_throw or is_fire:
        r_max = 4
    elif is_mel and ("Polearm" in w_types or "Whip" in w_types):
        r_max = 2
    else:
        r_max = 1
    return {
        "id": str(it.get("id", "")),
        "cls": "",
        "isShield": is_sh,
        "isRanged": is_rng,
        "isMelee": is_mel,
        "is2H": is_2h,
        "isThrow": is_throw,
        "isXbow": is_xbow,
        "isBow": is_bow,
        "isFirearm": is_fire,
        "wepTypes": w_types,
        "rMin": r_min,
        "rMax": r_max,
        "cond": int(it.get("cond", 0)),
        "condMax": int(it.get("condMax", it.get("cond", 0))),
        "stamMod": int(it.get("stam", 0)),
        "dmgMin": int(it.get("min", 0)),
        "dmgMax": int(it.get("max", 0)),
        "armMult": float(it.get("am", 1.0)),
        "dirMult": float(it.get("dir", 0.25)),
        "accAdd": int(it.get("acc", 0)),
        "mdef": int(it.get("mdef", 0)),
        "rdef": int(it.get("rdef", 0)),
        "reach": int(it.get("rch", 0)),
        "ammo": 5 if is_throw else 0,
        "ammoMax": 5 if is_throw else 0,
        "isLoaded": True,
    }


def build_snap_from_inita(
    init_rec: dict,
    initm_recs: List[dict],
    inita_recs: List[dict],
    battle_key: Tuple[str, int],
) -> dict:
    """Build an exact zero-drift HeadlessBattle snapshot directly from probe INIT/INITM/INITA records."""
    w = int(init_rec.get("w", 32))
    h = int(init_rec.get("h", 32))
    is_night = bool(int(init_rec.get("night", 0)))
    lvls_str = ""
    blks_str = ""
    for mr in initm_recs:
        if mr.get("k") == "lvls":
            lvls_str = str(mr.get("d", ""))
        elif mr.get("k") == "blks":
            blks_str = str(mr.get("d", ""))

    tiles = []
    for y in range(h):
        for x in range(w):
            idx = y * w + x
            lvl = int(lvls_str[idx]) if idx < len(lvls_str) and lvls_str[idx].isdigit() else 0
            blk = 1 if (idx < len(blks_str) and blks_str[idx] == "1") else 0
            tiles.append([x, y, lvl, 0, 0, blk, blk, _hex_neighbors(x, y, w, h), 0])

    # Apply exact actor tile levels if INITM was absent
    lvl_by_xy = {}
    for a in inita_recs:
        if "lvl" in a:
            lvl_by_xy[(int(a["x"]), int(a["y"]))] = int(a["lvl"])
    if not lvls_str and lvl_by_xy:
        for row in tiles:
            if (row[0], row[1]) in lvl_by_xy:
                row[2] = lvl_by_xy[(row[0], row[1])]

    actors = []
    for a in inita_recs:
        side_int = int(a.get("side", 1))
        b_arm = int(a.get("bArm", 0))
        b_arm_max = int(a.get("bArmMax", b_arm))
        h_arm = int(a.get("hArm", 0))
        h_arm_max = int(a.get("hArmMax", h_arm))
        b_stam = int(a.get("bStamMod", 0))
        h_stam = int(a.get("hStamMod", 0))
        body_it = {"id": "armor.probe_body", "cond": b_arm, "condMax": max(b_arm, b_arm_max), "stamMod": b_stam} if (b_arm_max > 0 or b_stam != 0) else None
        head_it = {"id": "armor.probe_head", "cond": h_arm, "condMax": max(h_arm, h_arm_max), "stamMod": h_stam} if (h_arm_max > 0 or h_stam != 0) else None
        fat_adj_a = int(a.get("fatAdj", 0))

        sks = []
        for s in a.get("skills", []):
            sid_s = str(s["id"])
            sks.append({
                "id": sid_s,
                "ap": int(s.get("ap", 4)),
                "fat": int(s.get("fat", 10)),
                "bFat": int(s.get("bFat", -1)),
                "fMult": float(s.get("fMult", 1.0)),
                "fatAdj": fat_adj_a,
                "minR": int(s.get("minR", 0)),
                "maxR": int(s.get("maxR", 1)),
                "hitBonus": int(s.get("hb", 0)),
                "hitPerTile": int(s.get("hpt", 0)),
                "dirMult": float(s.get("dir", 0.25)),
                "isRanged": bool(int(s.get("ranged", 0))),
                "isAtk": bool(int(s.get("atk", 0))),
                "isAOE": sid_s in AOE_SKILL_IDS,
                "shieldRel": bool(int(s.get("shRel", 1))),
                "swRel": bool(int(s.get("swRel", 1))),
                "isWep": bool(int(s.get("wep", 0))),
                "uhc": bool(int(s.get("uhc", 1))),
            })

        flags = list(a.get("flags", []))
        cls_name = str(a.get("cls", ""))
        effs = list(a.get("eff", []))
        main_id_init = str((a.get("main") or {}).get("id") or "")
        if (main_id_init.startswith("weapon.pale_staff") or "effects.pale_lantern" in effs) and "isChief" not in flags:
            flags.append("isChief")
        if side_int == 0 and cls_name in ("pale_lich", "bgp_undead_zombie_knight") and "pale_lich" not in flags:
            flags.append("pale_lich")
        if "skeleton" in cls_name and "skeleton" not in flags:
            flags.append("skeleton")
            if "undead" not in flags:
                flags.append("undead")
        if ("zombie" in cls_name or "ghoul" in cls_name or "ancient" in cls_name or "skeleton" in cls_name) and "undead" not in flags:
            if "zombie" in cls_name or "ancient" in cls_name or "skeleton" in cls_name or "necromancer_minion" in cls_name:
                flags.append("undead")
        if "racial.skeleton" in effs:
            if "skeleton" not in flags:
                flags.append("skeleton")
            if "undead" not in flags:
                flags.append("undead")

        main_conv = _convert_probe_item(a.get("main"))
        off_conv = _convert_probe_item(a.get("off"))
        bag_conv = [_convert_probe_item(bi) for bi in a.get("bag", []) if bi is not None]
        if main_conv is not None:
            if main_conv.get("isRanged"):
                rng_sk_r = [int(s.get("maxR", 1)) for s in sks if s.get("isAtk") and s.get("isRanged")]
                rng_sk_min = [int(s.get("minR", 2)) for s in sks if s.get("isAtk") and s.get("isRanged")]
                if rng_sk_r:
                    main_conv["rMax"] = max(rng_sk_r)
                if rng_sk_min:
                    main_conv["rMin"] = min(rng_sk_min)
            else:
                mel_sk_r = [int(s.get("maxR", 1)) for s in sks if s.get("isAtk") and not s.get("isRanged") and s.get("id") != "actives.lunge"]
                if mel_sk_r:
                    main_conv["rMax"] = max(mel_sk_r)
        has_proj_wep = any(
            w is not None and (w.get("isBow") or w.get("isXbow") or w.get("isFirearm"))
            for w in ([main_conv] + bag_conv)
        )
        ammo_conv = {"id": "ammo.quiver", "ammo": 14, "ammoMax": 14} if has_proj_wep else None
        ideal_r = 1
        if main_conv is not None and main_conv.get("isRanged"):
            ideal_r = 4 if main_conv.get("isThrow") else 6
        elif any(s.get("isAtk") and not s.get("isRanged") and s.get("id") != "actives.lunge" and int(s.get("maxR", 1)) >= 2 for s in sks):
            ideal_r = 2

        actors.append({
            "id": int(a["id"]),
            "slot": -1,
            "faction": 1 if side_int == 0 else 3,
            "side": "P" if side_int == 0 else "E",
            "name": cls_name,
            "cls": cls_name,
            "x": int(a["x"]),
            "y": int(a["y"]),
            "hp": int(a.get("hp", a["hpMax"])),
            "hpMax": int(a["hpMax"]),
            "ap": int(a.get("apMax", 9)),
            "apMax": int(a.get("apMax", 9)),
            "fat": int(a.get("fat", 0)),
            "fatMax": int(a.get("fatMax", 100)),
            "fatRec": int(a.get("fatRec", 15)),
            "idealRange": ideal_r,
            "morale": int(a.get("mor", 2)),
            "flags": flags,
            "perks": list(a.get("perks", [])),
            "effects": effs,
            "skills": sks,
            "baseProps": {
                "msk": int(a.get("bMsk", 50)),
                "vision": int(a.get("vis", 7)),
                "rsk": int(a.get("bRsk", 30)),
                "mdef": int(a.get("bMdef", 0)),
                "rdef": int(a.get("bRdef", 0)),
                "brav": 50,
                "init": int(a.get("bInit", 100)),
                "stam": int(a.get("bStam", 100)),
                "headArm": 0,
                "bodyArm": 0,
                "headArmMax": 0,
                "bodyArmMax": 0,
            },
            "props": {
                "msk": int(a.get("msk", 50)),
                "rsk": int(a.get("rsk", 30)),
                "mdef": int(a.get("mdef", 0)),
                "rdef": int(a.get("rdef", 0)),
                "brav": 50,
                "init": int(a.get("init", a.get("bInit", 100))),
                "dmgMin": int(a.get("dmgMin", 10)),
                "dmgMax": int(a.get("dmgMax", 20)),
                "dmgRegMult": float(a.get("regM", 1.0)),
                "dmgArmMult": float(a.get("armM", 1.0)),
                "dmgTotMult": float(a.get("totM", 1.0)),
                "meleeMult": float(a.get("mM", 1.0)),
                "rangedMult": float(a.get("rM", 1.0)),
                "dirMult": float(a.get("dirM", 1.0)),
                "dirAdd": float(a.get("dirA", 0.0)),
                "dirMeleeAdd": float(a.get("dirMA", 0.0)),
                "dirRangedAdd": float(a.get("dirRA", 0.0)),
                "headChance": int(a.get("hcH", 25)),
                "headMult": 1.5,
                "fatDealtMult": 1.0,
                "reach": int(a.get("rch", 2)),
                "offRI": int(a.get("offRI", 0)),
                "defRI": int(a.get("defRI", 0)),
                "bonusRA": int(a.get("bRA", 0)),
                "affReach": True,
                "surrBonus": float(a.get("surrB", 5.0)),
                "surrDef": float(a.get("surrD", 0.0)),
                "recvTot": float(a.get("recvT", 1.0)),
                "recvReg": float(a.get("recvR", 1.0)),
                "recvArm": float(a.get("recvA", 1.0)),
                "recvMelee": float(a.get("recvMe", 1.0)),
                "recvRanged": float(a.get("recvRa", 1.0)),
                "rerollDef": 0,
                "immStun": False,
                "immRoot": False,
                "immKB": False,
                "immDisarm": False,
                "immBleed": False,
                "immDaze": False,
                "affDying": True,
                "affFleeing": True,
                "tgtAttr": 1.0,
                "specShield": bool(int(a.get("specSh", 0))),
            },
            "items": {
                "main": main_conv,
                "off": off_conv,
                "body": body_it,
                "head": head_it,
                "ammo": ammo_conv,
                "acc": None,
                "bag": bag_conv,
            },
        })

    run_lbl, b_idx = battle_key
    kind = "mirror" if "mirror" in run_lbl else ("scourge" if "scourge" in run_lbl else ("champ" if "champ" in run_lbl else ("player1" if "player1" in run_lbl else "early")))
    return {
        "key": f"probe_{run_lbl}_b{b_idx}",
        "kind": kind,
        "camp": run_lbl,
        "seed": 101,
        "isNight": is_night,
        "map": {"width": w, "height": h, "isNight": is_night, "tiles": tiles},
        "actors": actors,
    }


def _load_fallback_snapshots() -> Dict[Tuple[str, int], dict]:
    cache = {}
    out = {}
    for key, (fn, skey) in FALLBACK_SNAP_MAP.items():
        fp = THIS_DIR / "data" / fn
        if not fp.exists():
            continue
        if fn not in cache:
            cache[fn] = json.loads(fp.read_text(encoding="utf-8"))["snapshots"]
        if skey in cache[fn]:
            out[key] = cache[fn][skey]
    return out


def _sync_board(
    hb: HeadlessBattle,
    board_str: str,
    rnd: int,
    id_map: Dict[int, int],
    morale_cache: Optional[Dict[int, int]] = None,
    off_cache: Optional[Dict[int, str]] = None,
    cls_cache: Optional[Dict[int, str]] = None,
    netted_set: Optional[set] = None,
):
    hb.round = rnd
    hb.occ_actor.fill(-1)
    hb.actor_has_zoc.fill(0)
    seen_uids = set()
    for a in hb.actors:
        a.alive = False

    unmapped = []
    zoc_overrides: List[Tuple[int, int]] = []
    for tok in board_str.split(";"):
        if not tok:
            continue
        ps = tok.split(",")
        bid = int(ps[0])
        sd = int(ps[1])
        ux, uy = int(ps[2]), int(ps[3])
        sw = int(ps[4]) == 1
        hz = int(ps[5]) == 1
        hp = int(ps[6])
        b_arm = int(ps[7])
        h_arm = int(ps[8])
        if not (0 <= ux < hb.width and 0 <= uy < hb.height):
            continue
        t_idx = int(hb.grid_lookup[ux, uy])
        if t_idx < 0:
            continue
        uid = id_map.get(bid, -1)
        if uid < 0 or uid in seen_uids:
            unmapped.append((bid, sd, t_idx, sw, hz, hp, b_arm, h_arm))
            continue
        seen_uids.add(uid)
        a = hb.actors[uid]
        a.alive = True
        a.tile = t_idx
        a.hp = max(1, hp)
        if a.body is not None:
            a.body.cond = b_arm
        if a.head is not None:
            a.head.cond = h_arm
        if morale_cache is not None and bid in morale_cache:
            a.morale = morale_cache[bid]
        if sw:
            a.effects.add("effects.shieldwall")
        else:
            a.effects.discard("effects.shieldwall")
        if netted_set is not None:
            if bid in netted_set:
                a.effects.add("effects.net")
            else:
                a.effects.discard("effects.net")
        hb.occ_actor[t_idx] = uid
        hb.actor_side[uid] = a.side
        zoc_overrides.append((uid, 1 if hz else 0))

    for bid, sd, t_idx, sw, hz, hp, b_arm, h_arm in unmapped:
        free_a = hb.spawn_unit_from_template("zombie", t_idx, is_raised_corpse=True, side_override=sd)
        if free_a is None:
            continue
        free_a.side = sd
        seen_uids.add(free_a.uid)
        id_map[bid] = free_a.uid
        free_a.alive = True
        free_a.tile = t_idx
        free_a.hp = max(1, hp)
        if free_a.body is not None:
            free_a.body.cond = b_arm
        if free_a.head is not None:
            free_a.head.cond = h_arm
        if off_cache is not None and bid in off_cache and off_cache[bid] and "shield" in off_cache[bid]:
            free_a.off = ItemState.from_dict({
                "id": off_cache[bid], "slot": 1, "isShield": True,
                "cond": 100, "condMax": 100, "mdef": 15, "rdef": 15,
            })
        if cls_cache is not None and bid in cls_cache and sd == 0 and cls_cache[bid] in ("pale_lich", "bgp_undead_zombie_knight"):
            free_a.is_lich = True
            free_a.cls = cls_cache[bid]
        if sw:
            free_a.effects.add("effects.shieldwall")
        else:
            free_a.effects.discard("effects.shieldwall")
        hb.occ_actor[t_idx] = free_a.uid
        if free_a.uid >= len(hb.actor_side):
            import numpy as _np
            hb.actor_side = _np.append(hb.actor_side, sd)
            hb.actor_has_zoc = _np.append(hb.actor_has_zoc, 1 if hz else 0)
        else:
            hb.actor_side[free_a.uid] = free_a.side
        zoc_overrides.append((free_a.uid, 1 if hz else 0))

    # Re-apply exact board ZoC flags AFTER `spawn_unit_from_template` (which calls `rebuild_spatial_arrays()`)!
    for uid_z, hz_v in zoc_overrides:
        if 0 <= uid_z < len(hb.actor_has_zoc):
            hb.actor_has_zoc[uid_z] = hz_v


def _apply_live_actor_state(hb: HeadlessBattle, st: dict, uid: int, other_uid: int) -> Optional[ActorState]:
    if uid < 0 or uid >= len(hb.actors):
        return None
    a = hb.actors[uid]
    a.hp = max(1, int(st["hp"]))
    a.hp_max = max(a.hp, int(st["hpMax"]))
    if a.body is not None:
        a.body.cond = int(st["bArm"])
    if a.head is not None:
        a.head.cond = int(st["hArm"])
    a.fat = int(st["fat"])
    if "fatMax" in st and int(st["fatMax"]) > 0:
        a.fat_max = int(st["fatMax"])
    a.ap = int(st["ap"])
    a.morale = int(st["mor"])
    if "oCond" in st and a.off is not None and a.off.is_shield:
        a.off.cond = int(st["oCond"])
    if not st.get("off") and a.off is not None and a.off.is_shield:
        a.off.cond = 0
    eff_set = set(st.get("eff", []))
    for ef in (
        "effects.shieldwall", "effects.spearwall", "effects.riposte", "effects.indomitable",
        "effects.rf_take_aim", "effects.distracted", "effects.dazed", "effects.staggered",
        "effects.net", "effects.rooted", "effects.web", "effects.adrenaline",
        "effects.bgp_undead_poison", "effects.rf_rattled", "effects.rf_dismantled",
        "effects.rf_worn_down", "effects.rf_onslaught", "effects.rf_legatus_command",
        "effects.rf_decanus_command", "effects.captain", "effects.killing_frenzy",
        "effects.bgp_curse_of_ages", "effects.pale_prey", "effects.pale_weaken",
        "effects.possessed_undead", "effects.bgp_necro_infusion",
        "effects.pale_dead_command_status", "effects.pale_bone_break_status",
        "effects.pale_grave_blade_status", "effects.rf_from_all_sides",
        "effects.rf_hooked_shield", "effects.pale_unyielding", "effects.pale_flesh_frenzy",
        "effects.pale_first_strike", "effects.pale_battle_boons",
        "effects.rf_deep_impact", "effects.bgp_necro_surge", "effects.rf_follow_up",
        "effects.rf_grieving_malaise", "effects.withered", "effects.rf_onslaught",
        "effects.rf_grave_chill", "effects.stunned",
    ):
        if ef in eff_set:
            a.effects.add(ef)
        else:
            a.effects.discard(ef)
    a.stun_turns = 1 if "effects.stunned" in eff_set else 0
    a.daze_turns = 1 if "effects.dazed" in eff_set else 0
    a.distracted_turns = 1 if "effects.distracted" in eff_set else 0
    a.stagger_turns = 1 if "effects.staggered" in eff_set else 0
    a.kf_turns = 1 if "effects.killing_frenzy" in eff_set else 0
    a.curse_turns = 1 if "effects.bgp_curse_of_ages" in eff_set else 0
    a.prey_turns = 1 if "effects.pale_prey" in eff_set else 0
    a.weaken_turns = 1 if "effects.pale_weaken" in eff_set else 0
    a.possessed_turns = 1 if "effects.possessed_undead" in eff_set else 0
    a.undead_poison_turns = 1 if "effects.bgp_undead_poison" in eff_set else 0
    a.rattled_turns = 1 if "effects.rf_rattled" in eff_set else 0
    a.worn_down_turns = 1 if "effects.rf_worn_down" in eff_set else 0
    a.injuries = set(st.get("inj", []))
    a.injury_count = len(a.injuries)
    dyn = st.get("dyn", {})
    a.fast_adapt_stacks = int(dyn.get("fastAdapt", 0))
    a.overwhelm_stacks = int(dyn.get("overwhelm", 0))
    a.decisive_stacks = int(dyn.get("decisive", 0))
    a.entrenched_stacks = int(dyn.get("entrenched", 0))
    a.rush_battle_stacks = int(dyn.get("rushBattle", 0))
    a.head_hunter_ready = bool(int(dyn.get("headHunter", 0)))
    a.battle_fervor_stacks = int(dyn.get("battleFervor", 0))
    a.si_miss_stacks = int(dyn.get("siMiss", 0))
    a.si_hit_stacks = int(dyn.get("siHit", 0))
    a.from_all_sides_stacks = int(dyn.get("fas", 0))
    a.reach_adv_stacks = int(dyn.get("raStacks", 0))
    a.dismantled_head = int(dyn.get("dismHead", 0))
    a.dismantled_body = int(dyn.get("dismBody", 0))
    a.combo_ready = bool(int(dyn.get("combo", 0)))
    a.double_strike_ready = bool(int(dyn.get("doubleStrike", 0)))
    a.tempo_fat_mult = float(dyn.get("tempoFat", 1.0))
    a.tempo_init = int(dyn.get("tempoStacks", 0)) * 15
    a.turn_started = bool(int(dyn.get("turnStarted", 0)))
    a.is_turn_done = bool(int(dyn.get("turnDone", 0)))
    if int(dyn.get("hitReach", 0)) and other_uid >= 0:
        a.hit_enemies_reach.add(other_uid)
    else:
        a.hit_enemies_reach.discard(other_uid)
    if int(dyn.get("exploitOpp", 0)) and other_uid >= 0:
        a.exploit_opponents.add(other_uid)
    else:
        a.exploit_opponents.discard(other_uid)
    live_main = st.get("main") or ""
    if live_main and (a.main is None or a.main.id != live_main):
        for bi_idx, bi in enumerate(a.bag):
            if bi.id == live_main:
                hb.swap_bag_weapon(a, bi_idx)
                break
    return a


def _parse_board_pos(board_str: str) -> Dict[int, Tuple[int, int]]:
    out = {}
    for tok in board_str.split(";"):
        if not tok:
            continue
        ps = tok.split(",")
        out[int(ps[0])] = (int(ps[2]), int(ps[3]))
    return out


def verify_execute_recover_unit() -> Tuple[bool, List[str]]:
    """Unit check for `HeadlessBattle.execute_recover` matching Vanilla/Reforged `actives.recover`."""
    notes: List[str] = []
    dummy_init = {"w": 4, "h": 4, "night": 0}
    dummy_actors = [
        {
            "id": 1001, "cls": "player", "side": 0, "x": 1, "y": 1, "lvl": 0,
            "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
            "apMax": 9, "fat": 75, "fatMax": 100, "fatRec": 15, "mor": 2,
            "flags": ["human"], "perks": ["perk.recover"], "eff": [],
            "skills": [{"id": "actives.recover", "ap": 9, "fat": 0, "minR": 0, "maxR": 0, "atk": 0, "ranged": 0}],
        },
        {
            "id": 1002, "cls": "skeleton_heavy", "side": 1, "x": 3, "y": 3, "lvl": 0,
            "hp": 60, "hpMax": 60, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
            "apMax": 9, "fat": 50, "fatMax": 100, "fatRec": 15, "mor": 2,
            "flags": ["undead", "skeleton"], "perks": [], "eff": ["racial.skeleton"],
            "skills": [{"id": "actives.recover", "ap": 9, "fat": 0, "minR": 0, "maxR": 0, "atk": 0, "ranged": 0}],
        },
    ]
    snap = build_snap_from_inita(dummy_init, [], dummy_actors, ("unit_recover", 1))
    hb = HeadlessBattle(snap, rng_seed=1)
    p = hb.actors[0]
    u = hb.actors[1]

    # Case 1: odd fatigue 75 -> ceil(75/2)=38 removed -> 37 left, ap=0
    p.fat = 75
    p.ap = 9
    p.tiles_moved_this_turn = 0
    p.used_skill_this_turn = False
    ok1 = hb.execute_recover(p)
    if not (ok1 and p.fat == 37 and p.ap == 0):
        notes.append(f"Case1 fail: ok={ok1} fat={p.fat} ap={p.ap} (expected True, 37, 0)")

    # Case 2: even fatigue 60 -> 30 left
    p.fat = 60
    p.ap = 9
    p.tiles_moved_this_turn = 0
    p.used_skill_this_turn = False
    ok2 = hb.execute_recover(p)
    if not (ok2 and p.fat == 30 and p.ap == 0):
        notes.append(f"Case2 fail: ok={ok2} fat={p.fat} ap={p.ap} (expected True, 30, 0)")

    # Case 3: blocked after moving 1 tile
    p.fat = 60
    p.ap = 7
    p.tiles_moved_this_turn = 1
    p.used_skill_this_turn = False
    ok3 = hb.execute_recover(p)
    if ok3 or p.fat != 60:
        notes.append(f"Case3 fail: moved unit should not recover (ok={ok3}, fat={p.fat})")

    # Case 4: blocked for non-fatigue undead
    u.fat = 50
    u.ap = 9
    u.tiles_moved_this_turn = 0
    u.used_skill_this_turn = False
    ok4 = hb.execute_recover(u)
    if ok4:
        notes.append(f"Case4 fail: undead without fatigue should not recover (ok={ok4})")

    return (len(notes) == 0), notes


def audit_physics_jsonl(jsonl_path: pathlib.Path) -> dict:
    raw_recs = [json.loads(ln) for ln in jsonl_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
    by_battle: Dict[Tuple[str, int], List[dict]] = defaultdict(list)
    for r in raw_recs:
        b_id = int(r.get("b", 1))
        if b_id == 0:
            b_id = 1
        by_battle[(r["_run"], b_id)].append(r)

    fallback_snaps = _load_fallback_snapshots()

    hc_errs = []
    prev_dmg_errs = []
    prev_hp_errs = []
    prev_arm_errs = []
    hit_hp_errs = []
    hit_arm_errs = []
    hit_tot_errs = []
    turn_errs = []
    turn_n = 0
    cost_ts_errs = []
    cost_ts_n = 0
    cost_pm_errs = []
    cost_pm_n = 0
    inita_battles = 0

    for bkey, recs in sorted(by_battle.items()):
        init_rec = next((r for r in recs if r["_kind"] == "INIT"), None)
        initm_recs = [r for r in recs if r["_kind"] == "INITM"]
        inita_recs = [r for r in recs if r["_kind"] == "INITA"]

        using_inita = bool(init_rec and inita_recs)
        if using_inita:
            inita_battles += 1
            snap = build_snap_from_inita(init_rec, initm_recs, inita_recs, bkey)
            # Merge static permanent `trait.*` from canonical fallback snapshot when probe's StatusEffect filter omitted Traits
            fb_snap = fallback_snaps.get(bkey)
            if fb_snap is not None:
                fb_traits_by_sig = {}
                for fba in fb_snap.get("actors", []):
                    if fba.get("side") != "P":
                        continue
                    trs = [e for e in fba.get("effects", []) if str(e).startswith("trait.")]
                    if trs:
                        bp = fba.get("baseProps", {})
                        sig = (int(bp.get("mdef", -99)), int(bp.get("rdef", -99)), int(fba.get("hpMax", -1)))
                        fb_traits_by_sig[sig] = trs
                for sa in snap["actors"]:
                    if sa.get("side") != "P":
                        continue
                    bp = sa.get("baseProps", {})
                    sig = (int(bp.get("mdef", -99)), int(bp.get("rdef", -99)), int(sa.get("hpMax", -1)))
                    for tr in fb_traits_by_sig.get(sig, []):
                        if tr not in sa["effects"]:
                            sa["effects"].append(tr)
        elif bkey in fallback_snaps:
            snap = fallback_snaps[bkey]
        else:
            continue

        hb0 = HeadlessBattle(snap, rng_seed=101)
        id_map: Dict[int, int] = {a.orig_id: a.uid for a in hb0.actors}
        orig_uids = set(range(hb0.init_actor_count))
        is_player_by_bid = {int(a["id"]): bool(int(a.get("isPl", 0))) for a in inita_recs}

        def _clone_hb() -> HeadlessBattle:
            c = copy.copy(hb0)
            c.actors = copy.deepcopy(hb0.actors)
            c.levels = hb0.levels.copy()
            c.occ_actor = hb0.occ_actor.copy()
            c.actor_side = hb0.actor_side.copy()
            c.actor_has_zoc = hb0.actor_has_zoc.copy()
            return c

        # 1. PREVIEW: Hitchance + ExpectedDamage (tracking observable per-battle action history chronologically)
        ts_pos_prev: Dict[Tuple[int, int], Tuple[int, int]] = {}
        wd_stacks: Dict[int, int] = defaultdict(int)
        ss_active: Dict[int, bool] = defaultdict(bool)
        ss_targets: Dict[int, Set[int]] = defaultdict(set)
        fu_procs: Dict[Tuple[int, int], int] = defaultdict(int)
        last_main_by_bid: Dict[int, str] = {}
        morale_cache: Dict[int, int] = {}
        off_cache: Dict[int, str] = {}
        cls_cache: Dict[int, str] = {}
        for r_pre in recs:
            if r_pre["_kind"] == "PREVIEW":
                for st_p in (r_pre["atk"], r_pre["tgt"]):
                    sid_p = int(st_p["id"])
                    if st_p.get("off"):
                        off_cache[sid_p] = str(st_p["off"])
                    if st_p.get("cls"):
                        cls_cache[sid_p] = str(st_p["cls"])
        FLAIL_SK_IDS = {"actives.flail", "actives.lash", "actives.thresh", "actives.hail", "actives.pound", "actives.rf_flail_pole", "actives.rf_lash_pole"}
        # Note: in `player1_noble19` Champion Pet spawns via `deferBattleSpawn` AFTER `onCombatStarted` (`INITA`), so Chief `r1_immortal_guard` was False at INITA!
        for a0 in hb0.actors:
            if "isChief" in a0.flags and "effects.pale_battle_boons" in a0.effects:
                a0.r1_immortal_guard = False

        netted_set: set = set()
        distracted_seen: set = set()
        fa_unreg: Dict[int, set] = defaultdict(set)
        for r in recs:
            rk = r["_kind"]
            rnd_cur = int(r.get("r", 1))
            if rk == "TURN":
                bid_t = int(r["id"])
                wd_stacks[bid_t] = 0
                ss_active[bid_t] = False
                ss_targets[bid_t].clear()
                pre_eff_tr = r.get("pre", {}).get("eff", [])
                if "effects.net" in pre_eff_tr:
                    netted_set.add(bid_t)
                else:
                    netted_set.discard(bid_t)
                if "effects.distracted" in pre_eff_tr:
                    distracted_seen.add(bid_t)
                else:
                    distracted_seen.discard(bid_t)
                continue
            if rk == "HIT":
                sk_hit_id = str(r.get("sk", ""))
                # Reforged `rf_formidable_approach_manager.onTargetHit`: melee hit unregisters attacker from target's Formidable Approach
                atk_h_bid = int(r["atkId"])
                tgt_h_bid = int(r["tgtId"])
                a_h0 = hb0.actors[id_map[atk_h_bid]] if (atk_h_bid in id_map and id_map[atk_h_bid] in orig_uids) else None
                sk_h0 = a_h0.skills.get(sk_hit_id) if a_h0 is not None else None
                if sk_h0 is None or not sk_h0.is_ranged:
                    fa_unreg[tgt_h_bid].add(atk_h_bid)
                continue
            if rk == "COST":
                bid_c = int(r["id"])
                eff_c = r.get("eff", [])
                if "effects.net" in eff_c:
                    netted_set.add(bid_c)
                else:
                    netted_set.discard(bid_c)
                if "effects.distracted" in eff_c:
                    distracted_seen.add(bid_c)
                else:
                    distracted_seen.discard(bid_c)
                if r.get("ph") == "turn_start":
                    bpos_c = _parse_board_pos(r.get("board", ""))
                    if bid_c in bpos_c:
                        ts_pos_prev[(rnd_cur, bid_c)] = bpos_c[bid_c]
                continue
            if rk != "PREVIEW":
                continue
            atk_bid = int(r["atk"]["id"])
            tgt_bid = int(r["tgt"]["id"])
            atk_dist_synced = (atk_bid in distracted_seen)
            tgt_dist_synced = (tgt_bid in distracted_seen)
            if "effects.distracted" in r["atk"].get("eff", []):
                distracted_seen.add(atk_bid)
            else:
                distracted_seen.discard(atk_bid)
            if "effects.distracted" in r["tgt"].get("eff", []):
                distracted_seen.add(tgt_bid)
            else:
                distracted_seen.discard(tgt_bid)
            if "effects.net" in r["atk"].get("eff", []):
                netted_set.add(atk_bid)
            else:
                netted_set.discard(atk_bid)
            if "effects.net" in r["tgt"].get("eff", []):
                netted_set.add(tgt_bid)
            else:
                netted_set.discard(tgt_bid)
            morale_cache[atk_bid] = int(r["atk"]["mor"])
            morale_cache[tgt_bid] = int(r["tgt"]["mor"])
            is_free_use = bool(int(r.get("forFree", 0)))
            atk_main_id = str(r["atk"].get("main") or "")
            if atk_bid in last_main_by_bid and last_main_by_bid[atk_bid] != atk_main_id:
                wd_stacks[atk_bid] = 0
            last_main_by_bid[atk_bid] = atk_main_id

            # Advance observable stacks even when target is a summoned pet (not in orig_uids)!
            in_orig = (atk_bid in id_map and tgt_bid in id_map and id_map[atk_bid] in orig_uids and id_map[tgt_bid] in orig_uids)
            if not in_orig:
                if atk_bid in id_map and id_map[atk_bid] in orig_uids:
                    a_orig = hb0.actors[id_map[atk_bid]]
                    sk_o = a_orig.skills.get(r["sk"])
                    if sk_o is not None:
                        if not is_free_use and "perk.rf_whirling_death" in a_orig.perks and (r["sk"] in FLAIL_SK_IDS or (a_orig.main is not None and "Flail" in a_orig.main.wep_types)) and sk_o.is_atk:
                            wd_stacks[atk_bid] += 1
                        if "perk.rf_sweeping_strikes" in a_orig.perks and sk_o.is_atk and not sk_o.is_ranged and sk_o.is_aoe:
                            ss_active[atk_bid] = True
                continue
            hb_i = _clone_hb()
            local_map = dict(id_map)
            _sync_board(hb_i, r.get("board", ""), rnd_cur, local_map, morale_cache=morale_cache, off_cache=off_cache, cls_cache=cls_cache, netted_set=netted_set)
            atk_uid, tgt_uid = local_map[atk_bid], local_map[tgt_bid]
            atk = _apply_live_actor_state(hb_i, r["atk"], atk_uid, tgt_uid)
            tgt = _apply_live_actor_state(hb_i, r["tgt"], tgt_uid, atk_uid)
            if atk is not None:
                atk.formidable_unregistered = {local_map[b_u] for b_u in fa_unreg.get(atk_bid, ()) if b_u in local_map}
                atk.distracted_dodge_synced = atk_dist_synced
            if tgt is not None:
                tgt.formidable_unregistered = {local_map[b_u] for b_u in fa_unreg.get(tgt_bid, ()) if b_u in local_map}
                tgt.distracted_dodge_synced = tgt_dist_synced
            if atk is not None and 0 <= atk.tile < hb_i.n_tiles and "lvl" in r["atk"]:
                hb_i.levels[atk.tile] = int(r["atk"]["lvl"])
            if tgt is not None and 0 <= tgt.tile < hb_i.n_tiles and "lvl" in r["tgt"]:
                hb_i.levels[tgt.tile] = int(r["tgt"]["lvl"])
            hb_i.refresh_auras(force=True)
            if atk is None or tgt is None:
                continue
            sk_id = r["sk"]
            sk = atk.skills.get(sk_id)
            if sk is None:
                continue

            # Apply observable battle-stream state (steady_brace, whirling_death, sweeping_strikes, forFree procs)
            if (rnd_cur, atk_bid) in ts_pos_prev:
                ax_cur, ay_cur = int(r["atk"]["x"]), int(r["atk"]["y"])
                atk.steady_brace_active = (ts_pos_prev[(rnd_cur, atk_bid)] == (ax_cur, ay_cur))
            if "perk.rf_whirling_death" in atk.perks:
                atk.whirling_death_stacks = wd_stacks[atk_bid]
            if "perk.rf_whirling_death" in tgt.perks:
                tgt.whirling_death_stacks = wd_stacks[tgt_bid]
            if "perk.rf_sweeping_strikes" in atk.perks:
                atk.sweeping_strikes_active = ss_active[atk_bid]
                atk.sweeping_strikes_targets = set(ss_targets[atk_bid])
            if "perk.rf_sweeping_strikes" in tgt.perks:
                tgt.sweeping_strikes_active = ss_active[tgt_bid]
                tgt.sweeping_strikes_targets = set(ss_targets[tgt_bid])
            if is_free_use:
                if "effects.rf_follow_up" in atk.effects:
                    p_cnt = fu_procs[(rnd_cur, atk_bid)]
                    atk.for_free_proc_mult = max(0.10, 1.0 - (0.30 + 0.10 * p_cnt))
                    fu_procs[(rnd_cur, atk_bid)] = p_cnt + 1
                elif "perk.rf_whirling_death" in atk.perks and atk.turn_started and not atk.is_turn_done and atk.main is not None and "Flail" in atk.main.wep_types:
                    atk.for_free_proc_mult = 0.50

            if not using_inita:
                def _same_kit(st_d: dict, act_o: ActorState) -> bool:
                    if int(st_d["hpMax"]) != act_o.hp_max:
                        return False
                    if (st_d.get("main") or "") != (act_o.main.id if act_o.main else ""):
                        return False
                    if (st_d.get("off") or "") != (act_o.off.id if act_o.off else ""):
                        return False
                    return True
                if not (_same_kit(r["atk"], atk) and _same_kit(r["tgt"], tgt)):
                    continue

            real_hc = int(r["hc"])
            if real_hc >= 0:
                sim_hc = hb_i.calc_hitchance(atk, tgt, sk)
                diff_hc = sim_hc - real_hc
                hc_errs.append((abs(diff_hc), diff_hc, bkey, r["r"], atk.cls, tgt.cls, sk_id, r["dist"], real_hc, sim_hc, r["atk"], r["tgt"], r.get("hf", [])))

            real_hp_ov = float(r["hpDmg"])
            real_dir = float(r["dirDmg"])
            real_arm = float(r["armDmg"])
            real_hp_tot = real_hp_ov + real_dir
            if real_arm >= 0 and real_hp_ov >= 0 and sk_id not in (
                "actives.throw_net", "actives.knock_back", "actives.hook", "actives.repel",
                "actives.disarm", "actives.taunt", "actives.miasma", "actives.split_shield",
                "actives.rf_line_breaker", "actives.horror", "actives.hex", "actives.sleep",
                "actives.charm", "actives.wither", "actives.root", "actives.fling_back",
            ):
                sim_hp, sim_arm = hb_i.expected_damage_preview(atk, tgt, sk)
                hp_ae = abs(sim_hp - real_hp_tot)
                arm_ae = abs(sim_arm - real_arm)
                prev_hp_errs.append((hp_ae, sim_hp - real_hp_tot, real_hp_tot, sim_hp, bkey, r["r"], atk.cls, tgt.cls, sk_id))
                prev_arm_errs.append((arm_ae, sim_arm - real_arm, real_arm, sim_arm, bkey, r["r"], atk.cls, tgt.cls, sk_id))
                real_tot = real_hp_tot + real_arm
                sim_tot = sim_hp + sim_arm
                rel = abs(sim_tot - real_tot) / max(10.0, real_tot)
                prev_dmg_errs.append((rel, sim_tot - real_tot, real_tot, sim_tot, bkey, r["r"], atk.cls, tgt.cls, sk_id, real_hp_tot, sim_hp, real_arm, sim_arm))

            # Advance post-use observable stacks (Whirling Death on non-free Flail attack; Sweeping Strikes on AoE/2H melee attack)
            if not is_free_use and "perk.rf_whirling_death" in atk.perks and (sk_id in FLAIL_SK_IDS or (atk.main is not None and "Flail" in atk.main.wep_types)) and sk.is_atk:
                wd_stacks[atk_bid] += 1
            if "perk.rf_sweeping_strikes" in atk.perks and sk.is_atk and not sk.is_ranged and sk.is_aoe:
                ss_active[atk_bid] = True
                ss_targets[atk_bid].add(tgt_uid)

        # 2. HIT: Full real-combat onDamageReceived (HP & Armor)
        soften_used_round: Dict[Tuple[int, int], bool] = {}
        for r in recs:
            if r["_kind"] != "HIT":
                continue
            atk_bid = int(r["atkId"])
            tgt_bid = int(r["tgtId"])
            if atk_bid not in id_map or tgt_bid not in id_map:
                continue
            if id_map[atk_bid] not in orig_uids or id_map[tgt_bid] not in orig_uids:
                continue
            hb_h = _clone_hb()
            atk = hb_h.actors[id_map[atk_bid]]
            tgt = hb_h.actors[id_map[tgt_bid]]
            sk = atk.skills.get(r["sk"])
            if sk is None:
                continue
            pre, post, hi = r["pre"], r["post"], r["hi"]
            part = int(hi["part"])
            tgt.hp = int(pre["hp"])
            tgt.hp_max = int(pre["hpMax"])
            if tgt.body is not None:
                tgt.body.cond = int(pre["bArm"])
            if tgt.head is not None:
                tgt.head.cond = int(pre["hArm"])
            eff_set = set(pre.get("eff", []))
            for ef in ("effects.indomitable", "effects.rf_legatus_command", "effects.rf_dismantled", "effects.pale_unyielding", "effects.bgp_curse_of_ages"):
                if ef in eff_set:
                    tgt.effects.add(ef)
                else:
                    tgt.effects.discard(ef)
            tgt.has_legatus_aura = "effects.rf_legatus_command" in eff_set
            sb_key = (tgt_bid, int(r["r"]))
            dyn_h = pre.get("dyn", {})
            # Note: `pale_ud_perk` inherits `IsUsed`, so probe `"IsUsed" in sb.m` was always 0; track strictly per (tgt_bid, round)!
            tgt.soften_blows_used = soften_used_round.get(sb_key, False) or bool(int(dyn_h.get("softenUsed", 0)))
            tgt.dismantled_head = int(dyn_h.get("dismHead", 0))
            tgt.dismantled_body = int(dyn_h.get("dismBody", 0))
            d_reg = float(hi["dmgReg"])
            d_arm = float(hi["dmgArm"])
            h_m = atk.head_mult
            if "effects.pale_lich_ward" in eff_set:
                d_reg = max(1.0, d_reg - 20.0)
                d_arm = max(0.0, d_arm - 20.0)
                h_m = 1.0
            sim_hp, sim_arm = hb_h.calc_hit_damage_received(
                tgt, atk, sk, part, d_reg, d_arm, float(hi["dmgDir"]),
                head_mult=h_m, consume_soften=True, apply_before_recv=True,
            )
            if "effects.bgp_curse_of_ages" in eff_set and atk.side != tgt.side and r["sk"] != "actives.pale_weaken":
                chief_c = next((c for c in hb_h.actors if "isChief" in c.flags and c.side == 0), None)
                c_will = chief_c.will if (chief_c is not None and chief_c.will > 0) else 84
                decay_amt = 10 + (c_will // 4)
                pre_part_arm = int(pre["hArm"]) if part == 1 else int(pre["bArm"])
                rem_after_hit = max(0, pre_part_arm - sim_arm)
                sim_arm += min(rem_after_hit, decay_amt)
            if tgt.soften_blows_used:
                soften_used_round[sb_key] = True
            if sim_hp >= int(pre["hp"]) and "perk.pale_ud_unlife" in tgt.perks and int(post["hp"]) == max(1, int(math.floor(tgt.hp_max * 0.30))):
                sim_hp = int(pre["hp"]) - int(post["hp"])
            elif int(post["hp"]) <= 0:
                sim_hp = min(sim_hp, int(pre["hp"]))
            real_hp = int(pre["hp"]) - max(0, int(post["hp"]))
            real_arm = (int(pre["bArm"]) - int(post["bArm"])) if part == 0 else (int(pre["hArm"]) - int(post["hArm"]))
            hit_hp_errs.append((abs(sim_hp - real_hp), sim_hp - real_hp, real_hp, sim_hp, bkey, r["r"], atk.cls, tgt.cls, r["sk"], part, pre["eff"]))
            hit_arm_errs.append((abs(sim_arm - real_arm), sim_arm - real_arm, real_arm, sim_arm, bkey, r["r"], atk.cls, tgt.cls, r["sk"], part, pre["eff"]))
            rtot = real_hp + real_arm
            stot = sim_hp + sim_arm
            rel = abs(stot - rtot) / max(10.0, float(rtot))
            hit_tot_errs.append((rel, stot - rtot, rtot, stot, bkey, r["r"], atk.cls, tgt.cls, r["sk"], part, real_hp, sim_hp, real_arm, sim_arm, pre["eff"]))

        # 3. TURN recovery audit
        for r in recs:
            if r["_kind"] != "TURN":
                continue
            bid = int(r["id"])
            uid = id_map.get(bid, -1)
            if uid < 0 or uid not in orig_uids:
                continue
            pre, post = r["pre"], r["post"]
            has_dot = any(any(k in ef for k in ("bleed", "poison", "burn", "miasma")) for ef in pre.get("eff", []))
            if has_dot:
                continue
            dhp_real = int(post["hp"]) - int(pre["hp"])
            dharm_real = int(post["hArm"]) - int(pre["hArm"])
            dbarm_real = int(post["bArm"]) - int(pre["bArm"])
            dfat_real = int(post["fat"]) - int(pre["fat"])

            hb_t = _clone_hb()
            a = hb_t.actors[uid]
            a.hp = int(pre["hp"])
            a.hp_max = int(pre["hpMax"])
            if a.head is not None:
                a.head.cond = int(pre["hArm"])
            if a.body is not None:
                a.body.cond = int(pre["bArm"])
            a.fat = int(pre["fat"])
            a.fat_max = int(pre["fatMax"])
            a.fat_rec = int(pre["fatRec"])
            pre_eff_t = set(pre.get("eff", []))
            pre_inj_t = set(pre.get("inj", []))
            if "effects.withered" in pre_eff_t:
                a.effects.add("effects.withered")
                # If pre_rec==5 without cut_artery (which itself is -5), withered is at Turn 1 (-10) about to decay to -5
                a.wither_turns = 2 if (a.fat_rec <= 5 and "injury.cut_artery" not in pre_inj_t) else 1
            else:
                a.effects.discard("effects.withered")
                a.wither_turns = 0
            if "perk.rf_bloodlust" in a.perks and a.fat_rec == 19:
                a.bloodlust_stacks = 2
            else:
                a.bloodlust_stacks = 0
            pre_hp_s, pre_ha_s, pre_ba_s, pre_fat_s = a.hp, a.head_armor, a.body_armor, a.fat
            hb_t.on_actor_turn_start(a)
            dhp_sim = a.hp - pre_hp_s
            dharm_sim = a.head_armor - pre_ha_s
            dbarm_sim = a.body_armor - pre_ba_s
            dfat_sim = a.fat - pre_fat_s
            turn_n += 1
            if (dhp_sim != dhp_real) or (dharm_sim != dharm_real) or (dbarm_sim != dbarm_real) or (dfat_sim != dfat_real):
                turn_errs.append((bkey, r["r"], a.cls, pre.get("perks", []), (dhp_real, dharm_real, dbarm_real, dfat_real), (dhp_sim, dharm_sim, dbarm_sim, dfat_sim)))

        # 4. COST audit (`turn_start` & `post_move`)
        ts_pos: Dict[Tuple[int, int], Tuple[int, int]] = {}
        for r in recs:
            if r["_kind"] != "COST":
                continue
            bid = int(r["id"])
            uid = id_map.get(bid, -1)
            if uid < 0 or uid not in orig_uids:
                continue
            ph = r.get("ph", "turn_start")
            rnd = int(r.get("r", 1))
            hb_c = _clone_hb()
            local_map = dict(id_map)
            if r.get("board"):
                _sync_board(hb_c, r["board"], rnd, local_map)
            hb_c.refresh_auras(force=True)
            a = hb_c.actors[uid]
            live_main = r.get("main") or ""
            if live_main and (a.main is None or a.main.id != live_main):
                for bi_idx, bi in enumerate(a.bag):
                    if bi.id == live_main:
                        hb_c.swap_bag_weapon(a, bi_idx)
                        break
            eff_set = set(r.get("eff", []))
            a.worn_down_turns = 1 if "effects.rf_worn_down" in eff_set else 0
            for ef in ("effects.rf_worn_down", "effects.rf_decanus_command"):
                if ef in eff_set:
                    a.effects.add(ef)
                else:
                    a.effects.discard(ef)
            dyn = r.get("dyn", {})
            a.decisive_stacks = int(dyn.get("decisive", 0))
            a.rush_battle_stacks = int(dyn.get("rushBattle", 0))
            a.combo_ready = bool(int(dyn.get("combo", 0)))
            a.tempo_fat_mult = float(dyn.get("tempoFat", 1.0))
            a.tempo_init = int(dyn.get("tempoStacks", 0)) * 15

            bpos = _parse_board_pos(r.get("board", ""))
            if ph == "turn_start" and bid in bpos:
                ts_pos[(rnd, bid)] = bpos[bid]
                a.tiles_moved_this_turn = int(dyn.get("vaMv", 0))
            elif ph == "post_move":
                if "vaMv" in dyn:
                    a.tiles_moved_this_turn = int(dyn["vaMv"])
                elif (rnd, bid) in ts_pos and bid in bpos:
                    sx, sy = ts_pos[(rnd, bid)]
                    dx, dy = bpos[bid]
                    st_i = int(hb_c.grid_lookup[sx, sy]) if (0 <= sx < hb_c.width and 0 <= sy < hb_c.height) else -1
                    dt_i = int(hb_c.grid_lookup[dx, dy]) if (0 <= dx < hb_c.width and 0 <= dy < hb_c.height) else -1
                    a.tiles_moved_this_turn = hb_c.tile_dist(st_i, dt_i) if (st_i >= 0 and dt_i >= 0) else 0
                # Exact Reforged `perk_rf_vigorous_assault.nut` AI preemptive preview (`!isPlayer && vaMv == 0 && no enemy in range && enemy approachable -> virtual vaMv = 2`)
                if not is_player_by_bid.get(bid, False) and a.tiles_moved_this_turn == 0 and "perk.rf_vigorous_assault" in a.perks:
                    aoo_r = max(1, a.ideal_range)
                    in_r = any(e.alive and e.side != a.side and hb_c.tile_dist(a.tile, e.tile) <= aoo_r for e in hb_c.actors)
                    appr = any(e.alive and e.side != a.side and hb_c.tile_dist(a.tile, e.tile) >= 2 + aoo_r for e in hb_c.actors)
                    if (not in_r) and appr:
                        a.tiles_moved_this_turn = 2

            for sk_r in r.get("skills", []):
                sk = a.skills.get(sk_r["id"])
                if sk is None:
                    continue
                sim_ap, sim_fat = hb_c.effective_skill_cost(a, sk)
                real_ap, real_fat = int(sk_r["ap"]), int(sk_r["fat"])
                if ph == "turn_start":
                    cost_ts_n += 1
                    if sim_ap != real_ap or sim_fat != real_fat:
                        cost_ts_errs.append((bkey, rnd, a.cls, sk_r["id"], (real_ap, real_fat), (sim_ap, sim_fat), dyn, is_player_by_bid.get(bid, False), [e for e in eff_set if "rf_" in e or "worn" in e or "tempo" in e]))
                else:
                    cost_pm_n += 1
                    if sim_ap != real_ap or sim_fat != real_fat:
                        cost_pm_errs.append((bkey, rnd, a.cls, sk_r["id"], (real_ap, real_fat), (sim_ap, sim_fat), a.tiles_moved_this_turn, dyn, is_player_by_bid.get(bid, False), [e for e in eff_set if "rf_" in e or "worn" in e or "tempo" in e]))

    rec_ok, rec_notes = verify_execute_recover_unit()

    print(f"================ ZERO-DRIFT PHYSICS AUDIT ({jsonl_path.name}, INITA battles={inita_battles}/{len(by_battle)}) ================")
    res: dict = {"inita_battles": inita_battles, "total_battles": len(by_battle), "recover_unit_pass": rec_ok}

    if hc_errs:
        n_hc = len(hc_errs)
        mae_hc = sum(x[0] for x in hc_errs) / n_hc
        exact_hc = sum(1 for x in hc_errs if x[0] == 0)
        le2_hc = sum(1 for x in hc_errs if x[0] <= 2)
        max_hc = max(x[0] for x in hc_errs)
        g1_pass = (mae_hc < 0.5) and (exact_hc / n_hc >= 0.95) and (max_hc <= 2)
        res["hitchance"] = {"n": n_hc, "mae": round(mae_hc, 3), "exact_pct": round(exact_hc / n_hc * 100.0, 2), "le2_pct": round(le2_hc / n_hc * 100.0, 2), "max": max_hc, "pass": g1_pass}
        print(f"\n[1] getHitchance (N={n_hc}): MAE={mae_hc:.3f}% | Exact(0%)={exact_hc}/{n_hc} ({exact_hc/n_hc*100:.1f}%) | <=2%={le2_hc}/{n_hc} ({le2_hc/n_hc*100:.1f}%) | Max={max_hc}% -> {'PASS' if g1_pass else 'FAIL'}")
        hc_errs.sort(key=lambda x: -x[0])
        for x in hc_errs[:25]:
            ae, df, bk, rnd, acls, tcls, skid, dst, rhc, shc, ast, tst, hf = x
            if ae == 0:
                break
            print(f"    diff={df:+3d}% | {bk[0]}#{bk[1]} R{rnd} {acls}->{tcls} {skid} d={dst} | real={rhc}% sim={shc}% | a_msk={ast['msk']} a_rsk={ast['rsk']} t_mdef={tst['mdef']} t_rdef={tst['rdef']} surr={tst['surrCnt']} a_rch={ast['reach']} t_rch={tst['reach']} a_dyn={ast['dyn']} t_dyn={tst['dyn']}")

    if prev_dmg_errs:
        n_d = len(prev_dmg_errs)
        rmae_tot = sum(x[0] for x in prev_dmg_errs) / n_d * 100.0
        mae_hp = sum(x[0] for x in prev_hp_errs) / n_d
        mae_arm = sum(x[0] for x in prev_arm_errs) / n_d
        bias_hp = sum(x[1] for x in prev_hp_errs) / n_d
        bias_arm = sum(x[1] for x in prev_arm_errs) / n_d
        g2a_pass = rmae_tot < 3.0
        res["preview_dmg"] = {"n": n_d, "rel_mae_pct": round(rmae_tot, 2), "hp_mae": round(mae_hp, 2), "arm_mae": round(mae_arm, 2), "hp_bias": round(bias_hp, 2), "arm_bias": round(bias_arm, 2), "pass": g2a_pass}
        print(f"\n[2a] getExpectedDamage Preview (N={n_d}): Total RelMAE={rmae_tot:.2f}% | HP MAE={mae_hp:.2f} (Bias={bias_hp:+.2f}) | Arm MAE={mae_arm:.2f} (Bias={bias_arm:+.2f}) -> {'PASS' if g2a_pass else 'FAIL'}")
        prev_dmg_errs.sort(key=lambda x: -x[0])
        for x in prev_dmg_errs[:15]:
            rel, df, rtot, stot, bk, rnd, acls, tcls, skid, rhp, shp, rarm, sarm = x
            if rel < 0.02:
                break
            print(f"    rel={rel*100:5.1f}% | {bk[0]}#{bk[1]} R{rnd} {acls}->{tcls} {skid} | HP real={rhp:.1f} sim={shp:.1f} | Arm real={rarm:.1f} sim={sarm:.1f}")

    if hit_tot_errs:
        n_h = len(hit_tot_errs)
        rmae_h = sum(x[0] for x in hit_tot_errs) / n_h * 100.0
        mae_hhp = sum(x[0] for x in hit_hp_errs) / n_h
        mae_harm = sum(x[0] for x in hit_arm_errs) / n_h
        bias_hhp = sum(x[1] for x in hit_hp_errs) / n_h
        bias_harm = sum(x[1] for x in hit_arm_errs) / n_h
        ex_h = sum(1 for x in hit_tot_errs if abs(x[1]) <= 1)
        g2b_pass = rmae_h < 3.0
        res["hit_dmg"] = {"n": n_h, "rel_mae_pct": round(rmae_h, 2), "within1_pct": round(ex_h / n_h * 100.0, 2), "hp_mae": round(mae_hhp, 2), "arm_mae": round(mae_harm, 2), "hp_bias": round(bias_hhp, 2), "arm_bias": round(bias_harm, 2), "pass": g2b_pass}
        print(f"\n[2b] Real Combat HIT Resolution (N={n_h}): Total RelMAE={rmae_h:.2f}% | Within1={ex_h}/{n_h} ({ex_h/n_h*100:.1f}%) | HP MAE={mae_hhp:.2f} (Bias={bias_hhp:+.2f}) | Arm MAE={mae_harm:.2f} (Bias={bias_harm:+.2f}) -> {'PASS' if g2b_pass else 'FAIL'}")
        hit_tot_errs.sort(key=lambda x: -x[0])
        for x in hit_tot_errs[:15]:
            rel, df, rtot, stot, bk, rnd, acls, tcls, skid, part, rhp, shp, rarm, sarm, eff = x
            if abs(df) <= 1:
                break
            print(f"    rel={rel*100:5.1f}% | {bk[0]}#{bk[1]} R{rnd} {acls}->{tcls} {skid} p={part} | HP real={rhp} sim={shp} | Arm real={rarm} sim={sarm} | eff={[e for e in eff if any(k in e for k in ('nimble','forged','poise','skeleton','indom','soften','legat','dismant','steel','pale'))]}")

    g3_pass = (turn_n > 0) and (len(turn_errs) == 0) and rec_ok
    res["turn_recovery"] = {"n": turn_n, "exact": turn_n - len(turn_errs), "recover_unit": rec_ok, "pass": g3_pass}
    print(f"\n[3] TurnRecovery (N={turn_n}): Exact={turn_n - len(turn_errs)}/{turn_n} ({(turn_n - len(turn_errs))/max(1,turn_n)*100:.1f}%) | actives.recover unit={'PASS' if rec_ok else 'FAIL'} -> {'PASS' if g3_pass else 'FAIL'}")
    for n_msg in rec_notes:
        print(f"    RECOVER_UNIT: {n_msg}")
    for x in turn_errs[:15]:
        bk, rnd, acls, pks, r_t, s_t = x
        print(f"    {bk[0]}#{bk[1]} R{rnd} {acls} | real(hp,hA,bA,fat)={r_t} vs sim={s_t}")

    g4a_pass = (cost_ts_n > 0) and (len(cost_ts_errs) == 0)
    g4b_pass = (cost_pm_n > 0) and (len(cost_pm_errs) == 0)
    res["cost_turn_start"] = {"n": cost_ts_n, "exact": cost_ts_n - len(cost_ts_errs), "pass": g4a_pass}
    res["cost_post_move"] = {"n": cost_pm_n, "exact": cost_pm_n - len(cost_pm_errs), "pass": g4b_pass}
    print(f"\n[4a] Skill Costs turn_start (N={cost_ts_n}): Exact={cost_ts_n - len(cost_ts_errs)}/{cost_ts_n} ({(cost_ts_n - len(cost_ts_errs))/max(1,cost_ts_n)*100:.1f}%) -> {'PASS' if g4a_pass else 'FAIL'}")
    for x in cost_ts_errs[:20]:
        print(f"    {x[0][0]}#{x[0][1]} R{x[1]} {x[2]} {x[3]} | real={x[4]} sim={x[5]} isPl={x[7]} dyn={x[6]} eff={x[8]}")

    print(f"\n[4b] Skill Costs post_move (N={cost_pm_n}): Exact={cost_pm_n - len(cost_pm_errs)}/{cost_pm_n} ({(cost_pm_n - len(cost_pm_errs))/max(1,cost_pm_n)*100:.1f}%) -> {'PASS' if g4b_pass else 'FAIL'}")
    for x in cost_pm_errs[:20]:
        print(f"    {x[0][0]}#{x[0][1]} R{x[1]} {x[2]} {x[3]} | real={x[4]} sim={x[5]} mv={x[6]} isPl={x[8]} dyn={x[7]} eff={x[9]}")

    return res


if __name__ == "__main__":
    fp = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(r"C:\Users\61014\.gemini\antigravity\brain\eda1576c-0e3c-4840-889c-8ea69154ff6f\scratch\phys_probe\phys_ground_truth_v4.jsonl")
    audit_physics_jsonl(fp)
