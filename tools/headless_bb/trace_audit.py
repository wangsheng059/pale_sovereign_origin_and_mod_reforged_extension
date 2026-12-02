"""Round 1-4 First-Step Action-Trace Replay Audit (`trace_audit.py`).

Synchronizes `HeadlessBattle` to each live decision state recorded by `--trace-actions`
in `ai_mirror_bench.py` and `ai_bench_runner.py` across the 3 representative `seed=101`
battles (`Mirror`, `Champion`, `Scourge`), evaluates `CrownJewelsAutopilotPolicy.step_turn`,
and reports exact Preferred Action Agreement (target >= 88%) plus per-mismatch diagnostics.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import subprocess
import sys
from collections import defaultdict
from typing import Dict, List, Optional, Set, Tuple

THIS_DIR = pathlib.Path(__file__).resolve().parent
MOD_SRC_DIR = THIS_DIR.parent.parent
ROOT_DIR = MOD_SRC_DIR.parent
BENCH_TOOLS_DIR = ROOT_DIR / "claude_project" / "ai_bench_tools"
if str(MOD_SRC_DIR) not in sys.path:
    sys.path.insert(0, str(MOD_SRC_DIR))

from tools.headless_bb.ai_policies import (  # noqa: E402
    DEFAULT_CROWN_PARAMS,
    CrownJewelsAutopilotPolicy,
)
from tools.headless_bb.engine import HeadlessBattle, SkillState  # noqa: E402

MULTI_SNAP_V3 = THIS_DIR / "data" / "snapshots_multi_v3.json"
MULTI_SNAP_V2 = THIS_DIR / "data" / "snapshots_multi_v2.json"
P1_SNAP_V2 = THIS_DIR / "data" / "snapshots_player1_v2.json"
EARLY_SNAP_V1 = THIS_DIR / "data" / "snapshots_early_v1.json"
SNAP_FILE = MULTI_SNAP_V3 if MULTI_SNAP_V3.exists() else (MULTI_SNAP_V2 if MULTI_SNAP_V2.exists() else (THIS_DIR / "data" / "snapshots_v1.json"))
BEST_PARAMS_FILE = THIS_DIR / "data" / "best_crown_params.json"


def load_all_snapshots() -> Dict[str, dict]:
    merged: Dict[str, dict] = {}
    # Load v2 first so legacy Noble17/Ancient15 traces resolve cleanly, then overlay v3 + player1_v2 + early_v1
    for fp in (MULTI_SNAP_V2, MULTI_SNAP_V3, P1_SNAP_V2, EARLY_SNAP_V1):
        if fp.exists():
            merged.update(json.loads(fp.read_text("utf-8")).get("snapshots", {}))
    return merged

PRIMARY_MELEE_SKILLS = {
    "actives.slash",
    "actives.chop",
    "actives.cleave",
    "actives.smite",
    "actives.bash",
    "actives.thrust",
    "actives.stab",
    "actives.impale",
    "actives.strike",
    "actives.prong",
    "actives.cudgel",
    "actives.bludgeon",
    "actives.hack",
    "actives.ruin",
    "actives.Hail",
    "actives.hammer",
    "actives.flail",
    "actives.overhead_strike",
    "actives.split_man",
    "actives.pound",
    "actives.military_pick",
    "actives.gash",
    "actives.whip",
    "actives.rf_voulge_cleave",
    "actives.batter",
    "actives.rf_gouge",
    "actives.rf_pummel",
    "actives.rf_flail_pole",
    "actives.decapitate",
    "actives.exesword_decapitate",
    "actives.rf_shield_bash",
    "actives.rf_deep_impact",
    "actives.rf_heavy_cleave",
    "actives.rf_sword_thrust",
    "actives.rf_halberd_impale",
    "actives.rf_halberd_sunder",
    "actives.rf_great_cleave",
}

BOW_SHOT_SKILLS = {"actives.quick_shot", "actives.aimed_shot"}


def normalize_skill_bucket(sid: str, beh: str = "") -> str:
    b_lo = beh.lower()
    if sid == "wait" or b_lo.endswith(".wait"):
        return "wait"
    if sid == "end":
        return "end"
    if sid == "move" or sid.startswith("engage.") or sid in ("Pale.Formation", "BGP_Frontline", "BGP.Frontline"):
        return "move"
    if sid in PRIMARY_MELEE_SKILLS or sid == "attack.default":
        return "melee_attack"
    if sid in ("actives.crush_armor", "actives.destroy_armor", "actives.demolish_armor"):
        return "crush_armor"
    if sid in ("actives.lash", "actives.rf_lash_pole"):
        return "lash"
    if sid in ("actives.knock_out", "actives.strike_down"):
        return "stun_attack"
    if sid in (
        "actives.reap",
        "actives.swing",
        "actives.shatter",
        "actives.split",
        "actives.thresh",
        "actives.round_swing",
        "actives.rf_cleaving_swing",
        "actives.rf_cleaving_split",
        "actives.split_axe",
    ):
        return "melee_aoe"
    if sid in BOW_SHOT_SKILLS or sid == "attack.bow":
        return "bow_shot"
    if sid in ("actives.shoot_bolt", "actives.shoot_stake", "actives.fire_handgonne"):
        return "shoot_bolt"
    if sid in ("actives.throw_javelin", "actives.throw_axe", "actives.throw_spear", "actives.throw_balls"):
        return "throw_attack"
    if sid in ("actives.reload_bolt", "actives.reload_handgonne"):
        return "reload"
    if sid in ("actives.rotation", "actives.rf_dynamic_duo_shuffle", "Pale.ChampionRotation"):
        return "rotation"
    if sid in ("actives.bgp_necro_raise", "actives.raise_undead"):
        return "raise_undead"
    if sid in ("actives.shieldwall", "actives.spearwall", "actives.riposte", "actives.indomitable"):
        return sid
    if sid.startswith("special.rf_") or sid == "actives.rf_follow_up":
        return "rf_stance"
    return sid


def find_snap_for_kind(snaps: Dict[str, dict], kind: str, camp_hint: str = "") -> dict:
    camps_try = [camp_hint] if camp_hint else ["Noble19", "Noble17", "Noble18", "Noble20", "Nomad20", "Nomad22"]
    for ch in camps_try:
        for k_try in (kind, "player1" if kind == "bench" else kind):
            prefix = f"{k_try}_{ch}_s101"
            for k, v in snaps.items():
                if k.startswith(prefix):
                    return v
        # Fallback: match any seed for (kind, ch)
        for k, v in snaps.items():
            if k.startswith(f"{kind}_{ch}_"):
                return v
    raise KeyError(f"No snapshot matching {kind}_{camps_try}_s101 in {list(snaps.keys())[:6]}")


def parse_units_map(units_str: str) -> Dict[int, List[str]]:
    out: Dict[int, List[str]] = {}
    for u_str in units_str.split(";"):
        if not u_str:
            continue
        parts = u_str.split(",")
        out[int(parts[0])] = parts
    return out


MIRROR_NOBLE17_SLOT_CLS = {
    0: "rf_footman_heavy", 1: "rf_footman_heavy", 2: "rf_footman_heavy", 3: "rf_footman_heavy",
    4: "noble_footman",
    5: "rf_billman_heavy", 6: "rf_billman_heavy", 7: "rf_billman_heavy",
    8: "noble_billman",
    9: "rf_arbalester_heavy", 10: "rf_arbalester_heavy", 11: "rf_arbalester_heavy",
    12: "rf_man_at_arms",
    13: "noble_greatsword",
    14: "rf_marshal",
    15: "knight",
    16: "rf_squire",
}

MIRROR_NOBLE18_SLOT_CLS = {
    0: "rf_footman_heavy", 1: "rf_footman_heavy", 2: "rf_footman_heavy",
    3: "rf_footman_heavy", 4: "rf_footman_heavy",
    5: "noble_footman",
    6: "rf_billman_heavy", 7: "rf_billman_heavy", 8: "rf_billman_heavy",
    9: "noble_billman",
    10: "rf_arbalester_heavy", 11: "rf_arbalester_heavy", 12: "rf_arbalester_heavy",
    13: "rf_man_at_arms",
    14: "noble_greatsword",
    15: "rf_marshal",
    16: "knight",
    17: "rf_squire",
}

MIRROR_NOBLE19_SLOT_CLS = {
    0: "rf_footman_heavy", 1: "rf_footman_heavy", 2: "rf_footman_heavy",
    3: "rf_footman_heavy", 4: "rf_footman_heavy",
    5: "noble_footman",
    6: "rf_billman_heavy", 7: "rf_billman_heavy", 8: "rf_billman_heavy", 9: "rf_billman_heavy",
    10: "noble_billman",
    11: "rf_arbalester_heavy", 12: "rf_arbalester_heavy", 13: "rf_arbalester_heavy",
    14: "rf_man_at_arms",
    15: "noble_greatsword",
    16: "rf_marshal",
    17: "knight",
    18: "rf_squire",
}

MIRROR_NOBLE20_SLOT_CLS = {
    0: "rf_footman_heavy", 1: "rf_footman_heavy", 2: "rf_footman_heavy",
    3: "rf_footman_heavy", 4: "rf_footman_heavy", 5: "rf_footman_heavy",
    6: "noble_footman",
    7: "rf_billman_heavy", 8: "rf_billman_heavy", 9: "rf_billman_heavy", 10: "rf_billman_heavy",
    11: "noble_billman",
    12: "rf_arbalester_heavy", 13: "rf_arbalester_heavy", 14: "rf_arbalester_heavy",
    15: "rf_man_at_arms",
    16: "noble_greatsword",
    17: "rf_marshal",
    18: "knight",
    19: "rf_squire",
}

MIRROR_NOMAD20_SLOT_CLS = {
    0: "nomad_outlaw", 1: "nomad_outlaw", 2: "nomad_outlaw",
    3: "nomad_outlaw", 4: "nomad_outlaw", 5: "nomad_outlaw", 6: "nomad_outlaw",
    7: "nomad_archer", 8: "nomad_archer", 9: "nomad_archer",
    10: "nomad_archer", 11: "nomad_archer", 12: "nomad_archer",
    13: "nomad_leader",
    14: "executioner", 15: "executioner",
    16: "desert_devil", 17: "desert_devil",
    18: "desert_stalker", 19: "desert_stalker",
}

MIRROR_BARBARIAN16_SLOT_CLS = {
    0: "barbarian_champion", 1: "barbarian_champion",
    2: "barbarian_champion", 3: "barbarian_champion",
    4: "barbarian_drummer",
    5: "barbarian_beastmaster",
    6: "unhold_frost_armored",
    7: "barbarian_marauder", 8: "barbarian_marauder",
    9: "barbarian_marauder", 10: "barbarian_marauder",
    11: "barbarian_thrall", 12: "barbarian_thrall", 13: "barbarian_thrall",
    14: "barbarian_thrall", 15: "barbarian_thrall",
}


def build_persistent_uid_map(snap: dict, records: List[dict]) -> Dict[int, int]:
    """Build exact 1:1 `bb_id -> snapshot_uid` mapping across a battle's trace records."""
    hb0 = HeadlessBattle(snap, rng_seed=101)
    mapping: Dict[int, int] = {}
    used_uids: Set[int] = set()
    is_mirror = snap.get("kind") == "mirror"

    # Collect known class names per bb_id from actor turns + unit rows + MirrorSlot table
    bb_cls: Dict[int, str] = {}
    first_units = parse_units_map(records[0]["units"]) if records else {}
    if is_mirror:
        slot_tbl = (
            MIRROR_NOBLE17_SLOT_CLS if snap.get("camp") == "Noble17"
            else (MIRROR_NOBLE18_SLOT_CLS if snap.get("camp") == "Noble18"
                  else (MIRROR_NOBLE19_SLOT_CLS if snap.get("camp") == "Noble19"
                        else (MIRROR_NOBLE20_SLOT_CLS if snap.get("camp") == "Noble20"
                              else (MIRROR_NOMAD20_SLOT_CLS if snap.get("camp") == "Nomad20"
                                    else (MIRROR_BARBARIAN16_SLOT_CLS if snap.get("camp") == "Barbarian16" else {})))))
        )
        for bid, parts in first_units.items():
            sl = int(parts[2])
            if sl in slot_tbl:
                bb_cls[bid] = slot_tbl[sl]
    for rec in records:
        aid = int(rec["actor_id"])
        if rec.get("cls"):
            bb_cls[aid] = rec["cls"]
        for bid, parts in parse_units_map(rec.get("units", "")).items():
            if len(parts) > 23 and parts[23]:
                bb_cls[bid] = parts[23]

    # 1. Exact `(side == 0, slot)` match for non-mirror Player roster brothers (`champ` / `scourge`)
    if not is_mirror:
        by_side_slot = {(a.side, a.slot): a.uid for a in hb0.actors if a.side == 0 and a.slot >= 0}
        for bid, parts in first_units.items():
            side, slot = int(parts[1]), int(parts[2])
            fac = int(parts[16]) if len(parts) > 16 else (1 if side == 0 else 3)
            if side == 0 and fac == 1 and (side, slot) in by_side_slot and by_side_slot[(side, slot)] not in used_uids:
                uid = by_side_slot[(side, slot)]
                mapping[bid] = uid
                used_uids.add(uid)

    # 2. Exact initial `(side, cls, x, y)` match on Record 0
    by_side_xy: Dict[Tuple[int, int, int], int] = {}
    for a in hb0.actors:
        ax, ay = int(hb0.pos_x[a.tile]), int(hb0.pos_y[a.tile])
        by_side_xy[(a.side, ax, ay)] = a.uid
    for bid, parts in first_units.items():
        if bid in mapping:
            continue
        side, ux, uy = int(parts[1]), int(parts[3]), int(parts[4])
        key = (side, ux, uy)
        if key in by_side_xy and by_side_xy[key] not in used_uids:
            cand_a = hb0.actors[by_side_xy[key]]
            c_hint = bb_cls.get(bid, "")
            if not c_hint or cand_a.cls == c_hint:
                mapping[bid] = cand_a.uid
                used_uids.add(cand_a.uid)

    # 3. Match remaining Record-0 baseline units strictly by `(side, cls, hp, b_arm, h_arm)`
    for bid, parts in first_units.items():
        if bid in mapping:
            continue
        side = int(parts[1])
        fac = int(parts[16]) if len(parts) > 16 else (1 if side == 0 else 3)
        if side == 0 and fac == 2:
            continue  # Dynamically spawned summon/pet
        hp, b_arm, h_arm = int(parts[5]), int(parts[6]), int(parts[7])
        c_hint = bb_cls.get(bid, "")
        best_uid = -1
        best_dist = 999999
        for a in hb0.actors:
            if a.uid in used_uids or a.side != side:
                continue
            if c_hint and a.cls != c_hint:
                continue
            a_barm = a.body.cond_max if a.body is not None else 0
            a_harm = a.head.cond_max if a.head is not None else 0
            d_stat = abs(a.hp_max - hp) * 4 + abs(a_barm - b_arm) + abs(a_harm - h_arm)
            if d_stat < best_dist:
                best_dist = d_stat
                best_uid = a.uid
        if best_uid < 0:
            for a in hb0.actors:
                if a.uid not in used_uids and a.side == side:
                    best_uid = a.uid
                    break
        if best_uid >= 0:
            mapping[bid] = best_uid
            used_uids.add(best_uid)

    return mapping


def infer_ground_truth_action(
    rec: dict,
    next_rec: Optional[dict],
    actor_main_kind: str,
) -> Tuple[str, int, int]:
    """Infer exact ground-truth first action bucket and destination `(rx, ry)` from `rec` + `next_rec`."""
    sid = rec["skill_id"]
    beh = rec.get("beh", "")
    aid = int(rec["actor_id"])
    fx, fy = int(rec["from_x"]), int(rec["from_y"])
    dx, dy = int(rec["dest_x"]), int(rec["dest_y"])

    same_round_next = next_rec is not None and next_rec.get("round") == rec.get("round")
    next_u_map = parse_units_map(next_rec["units"]) if same_round_next and next_rec is not None else {}
    next_tq = [int(x) for x in next_rec.get("tq", "").split(",") if x and x != "none"] if same_round_next and next_rec is not None else []

    if beh == "Idle":
        if same_round_next and aid in next_tq:
            return "wait", fx, fy
        return "end", fx, fy

    if beh in ("Engage.Melee", "Engage.Ranged", "BGP.Frontline", "Pale.Formation", "RF.CoverAlly"):
        if sid == "wait":
            return "wait", fx, fy
        if beh == "BGP.Frontline" and sid.startswith("actives."):
            return normalize_skill_bucket(sid, beh), dx, dy
        if same_round_next and aid in next_u_map:
            np = next_u_map[aid]
            nx, ny, nap, ntd = int(np[3]), int(np[4]), int(np[8]), int(np[12])
            if nx == fx and ny == fy and ntd == 0 and aid in next_tq:
                # `WaitBeforeMoving` inside Engage.Melee / Engage.Ranged!
                return "wait", fx, fy
            if nx == fx and ny == fy and ntd == 1 and nap == int(parse_units_map(rec["units"])[aid][8]):
                return "end", fx, fy
            if nx != fx or ny != fy:
                return "move", nx, ny
        return "move", dx, dy

    if beh == "Attack.Bow":
        if actor_main_kind == "xbow":
            return "shoot_bolt", dx, dy
        if actor_main_kind == "throw":
            return "throw_attack", dx, dy
        return "bow_shot", dx, dy

    if beh == "AP.StepNHit":
        # Composite 1-tile step + strike: check next_u_map for step destination if available
        return "step_n_hit", dx, dy

    return normalize_skill_bucket(sid, beh), dx, dy


def sync_and_eval_record(
    snap: dict,
    rec: dict,
    next_rec: Optional[dict],
    policy: CrownJewelsAutopilotPolicy,
    persistent_map: Dict[int, int],
    waited_ids: Set[int],
    seen_form_zombies: Set[int],
    seen_form_skels: Set[int],
    unleashed_dog_owners: Optional[Set[int]] = None,
    active_wep_mode: Optional[Dict[int, str]] = None,
    throws_used: Optional[Dict[int, int]] = None,
    discovered_ids: Optional[Set[int]] = None,
    used_rally_ids: Optional[Set[int]] = None,
) -> Tuple[bool, str, str, str]:
    """Reconstruct exact live board state from `rec` onto `HeadlessBattle` and evaluate 1 decision."""
    hb = HeadlessBattle(snap, rng_seed=101)
    hb.trace_actions = True
    hb.round = int(rec["round"])
    hb.company_contact = rec.get("contact", "0") == "1"
    orig_tiles = {a.uid: a.tile for a in hb.actors}

    hb.occ_actor.fill(-1)
    for a in hb.actors:
        a.alive = False

    used_uids: Set[int] = set()
    bb_id_to_uid: Dict[int, int] = {}

    raw_units = [u for u in rec.get("units", "").split(";") if u]
    for u_str in raw_units:
        parts = u_str.split(",")
        bb_id = int(parts[0])
        side = int(parts[1])
        ux, uy = int(parts[3]), int(parts[4])
        hp = int(parts[5])
        b_arm = int(parts[6])
        h_arm = int(parts[7])
        ap = int(parts[8])
        fat = int(parts[9])
        morale = int(parts[10])
        w_spent = (int(parts[11]) == 1) or (bb_id in waited_ids)
        t_done = int(parts[12]) == 1
        has_sw = int(parts[13]) == 1
        has_ta = int(parts[14]) == 1
        is_loaded = int(parts[15]) == 1

        fac = int(parts[16]) if len(parts) > 16 else (1 if side == 0 else 3)
        is_lich = (int(parts[17]) == 1) if len(parts) > 17 else False
        is_form_sum = (int(parts[18]) == 1) if len(parts) > 18 else False
        poss_t = int(parts[19]) if len(parts) > 19 else 0
        inf_t = int(parts[20]) if len(parts) > 20 else 0
        prey_t = int(parts[21]) if len(parts) > 21 else 0
        curse_t = int(parts[22]) if len(parts) > 22 else 0
        u_cls = parts[23] if len(parts) > 23 else ""
        has_bone = (int(parts[24]) == 1) if len(parts) > 24 else False
        has_tendon = (int(parts[25]) == 1) if len(parts) > 25 else False
        has_vis = (int(parts[26]) == 1) if len(parts) > 26 else None
        has_dist = (int(parts[27]) == 1) if len(parts) > 27 else False
        has_root = (int(parts[28]) == 1) if len(parts) > 28 else False
        has_stun = (int(parts[29]) == 1) if len(parts) > 29 else False
        has_spw = (int(parts[30]) == 1) if len(parts) > 30 else False
        has_rip = (int(parts[31]) == 1) if len(parts) > 31 else False

        if is_form_sum:
            if "skeleton" in u_cls:
                seen_form_skels.add(bb_id)
            else:
                seen_form_zombies.add(bb_id)

        if not (0 <= ux < hb.width and 0 <= uy < hb.height):
            continue
        t_idx = int(hb.grid_lookup[ux, uy])
        if t_idx < 0:
            continue

        uid = -1
        if bb_id in persistent_map and persistent_map[bb_id] not in used_uids:
            uid = persistent_map[bb_id]
        elif side == 0 and (fac == 2 or "wolf" in u_cls or "hound" in u_cls or "dog" in u_cls):
            if is_lich and "lich" not in hb.templates and "skeleton_light" in u_cls:
                tmpl, is_rc = "skeleton", False
            elif is_lich:
                tmpl, is_rc = "lich", False
            elif "skeleton" in u_cls:
                tmpl, is_rc = "skeleton", False
            elif "wolf" in u_cls or "hound" in u_cls or "dog" in u_cls:
                tmpl, is_rc = ("dreadwolf" if ("dire" in u_cls or "dread" in u_cls) else "warhound"), False
            else:
                tmpl, is_rc = "zombie", (not is_form_sum)
            spawned = hb.spawn_unit_from_template(tmpl, t_idx, is_raised_corpse=is_rc)
            if spawned is not None:
                uid = spawned.uid
                spawned.orig_id = bb_id
                spawned.is_formation_summon = is_form_sum
                if is_lich and "skeleton_light" in u_cls:
                    spawned.is_lich = True
                    spawned.is_promoted_lich = False
                    spawned.is_summon = False
                    spawned.cls = u_cls
                    spawned.hp_max = max(hp, 38)
                    if "actives.thrust" not in spawned.skills:
                        base_sk0 = next((s for s in spawned.skills.values() if s.is_atk and not s.is_ranged), None)
                        if base_sk0 is not None:
                            import copy as _copy0
                            sp_sk = _copy0.copy(base_sk0)
                            sp_sk.id = "actives.thrust"
                            sp_sk.cls = "thrust"
                            sp_sk.ap = 4
                            sp_sk.max_r = 1
                            spawned.skills = {"actives.thrust": sp_sk}
                            if "actives.shieldwall" in spawned.skills or spawned.off is not None:
                                from .engine import SkillState as _SkillState
                                spawned.skills["actives.shieldwall"] = _SkillState(
                                    id="actives.shieldwall", cls="shieldwall", ap=4, fat=0, min_r=0, max_r=0, max_lvl=0,
                                    is_atk=False, is_ranged=False, is_aoe=False, is_wep=False, is_targeted=False,
                                    dir_mult=0.0, hit_bonus=0, hit_per_tile=0, shield_rel=True, sw_rel=True, spw_rel=False,
                                    ign_rip=False, free_uses_left=0, scourge=False,
                                )
                if tmpl in ("warhound", "dreadwolf"):
                    spawned.flags.discard("undead")
                    spawned.off = None
                    spawned.cls = u_cls or tmpl
                if u_cls == "bgp_undead_zombie_knight" and int(rec.get("actor_id", -1)) == bb_id and rec.get("skill_id") in ("actives.batter", "actives.rf_flail_pole", "actives.impale", "actives.strike"):
                    import copy as _copy
                    spawned.ideal_range = 2
                    base_sk = next((s for s in spawned.skills.values() if s.is_atk and not s.is_ranged), None)
                    if base_sk is not None:
                        b_sk = _copy.copy(base_sk)
                        b_sk.id = str(rec.get("skill_id"))
                        b_sk.ap = 6
                        b_sk.max_r = 2
                        spawned.skills[b_sk.id] = b_sk
        else:
            for a in hb.actors:
                if a.uid not in used_uids and a.side == side and (not u_cls or a.cls == u_cls):
                    uid = a.uid
                    break

        if uid < 0:
            continue

        used_uids.add(uid)
        bb_id_to_uid[bb_id] = uid
        act = hb.actors[uid]
        act.alive = True
        act.tile = t_idx
        if has_vis is None and act.side != 0 and uid in orig_tiles and t_idx != orig_tiles[uid]:
            act.init_vis = True
        hb.occ_actor[t_idx] = uid
        act.hp = max(1, hp)
        act.hp_max = max(act.hp, act.hp_max)
        if act.body is not None:
            act.body.cond = b_arm
            act.body.cond_max = max(act.body.cond_max, b_arm)
        if act.head is not None:
            act.head.cond = h_arm
            act.head.cond_max = max(act.head.cond_max, h_arm)
        act.ap = ap
        act.fat = fat
        act.morale = morale
        act.wait_spent = w_spent
        act.is_turn_done = t_done
        if has_sw:
            act.effects.add("effects.shieldwall")
        else:
            act.effects.discard("effects.shieldwall")
        if has_ta:
            act.effects.add("effects.rf_take_aim")
        else:
            act.effects.discard("effects.rf_take_aim")
        if act.main is not None and (act.main.is_xbow or act.main.is_firearm):
            act.main.is_loaded = is_loaded
        act.possessed_turns = poss_t
        act.infusion_turns = inf_t
        act.prey_turns = prey_t
        act.curse_turns = curse_t
        if has_bone:
            act.effects.add("effects.bgp_graft_bone")
        if has_tendon:
            act.effects.add("effects.bgp_graft_tendon")
            act.graft_tendon = True
        if has_dist:
            act.distracted_turns = max(act.distracted_turns, 1)
            act.effects.add("effects.distracted")
        else:
            act.distracted_turns = 0
            act.effects.discard("effects.distracted")
        if has_root:
            act.effects.add("effects.net")
        else:
            act.effects.discard("effects.net")
            act.effects.discard("effects.rooted")
            act.effects.discard("effects.web")
        if has_stun:
            act.stun_turns = max(act.stun_turns, 1)
        else:
            act.stun_turns = 0
        if has_spw:
            act.effects.add("effects.spearwall")
        else:
            act.effects.discard("effects.spearwall")
        if has_rip:
            act.effects.add("effects.riposte")
        else:
            act.effects.discard("effects.riposte")
        if has_vis is not None and act.side != 0:
            act.live_vis_override = has_vis
        if is_lich or act.is_lich:
            act.is_lich = True
            if "skeleton_light" in u_cls:
                act.is_promoted_lich = False
            elif not act.is_promoted_lich and ("effects.pale_barrow_dread" in act.effects or "bgp_eternal_guard" in act.flags or act.hp_max >= 100):
                act.is_promoted_lich = True
            hb.lich_deployed = True
            hb.lich_uid = uid
            if "isChief" not in act.flags:
                for c in hb.actors:
                    if c.alive and "isChief" in c.flags:
                        c.skills.pop("actives.unleash_companion", None)
        if unleashed_dog_owners and bb_id in unleashed_dog_owners:
            act.skills.pop("actives.unleash_companion", None)
        if used_rally_ids and bb_id in used_rally_ids:
            act.skills.pop("actives.rally_the_troops", None)
        if throws_used and bb_id in throws_used:
            t_used = throws_used[bb_id]
            for it_t in ([act.main] if act.main is not None else []) + list(act.bag):
                if it_t.is_throw:
                    it_t.ammo = max(0, it_t.ammo - t_used)
        if active_wep_mode and bb_id in active_wep_mode:
            w_mode = active_wep_mode[bb_id]
            if w_mode == "throw" and act.main is not None and not act.main.is_throw:
                for b_i, bi in enumerate(act.bag):
                    if bi.is_throw and bi.ammo > 0:
                        hb.swap_bag_weapon(act, b_i)
                        break
            elif w_mode == "proj" and (act.main is None or act.main.is_throw or not act.main.is_ranged):
                for b_i, bi in enumerate(act.bag):
                    if bi.is_ranged and not bi.is_throw:
                        hb.swap_bag_weapon(act, b_i)
                        act.main.is_loaded = is_loaded
                        break
            elif w_mode == "melee" and (act.main is None or act.main.is_ranged):
                for b_i, bi in enumerate(act.bag):
                    if bi.is_melee:
                        hb.swap_bag_weapon(act, b_i)
                        break

    # Reconstruct exact free summon charges left from Chief's perks (2 each with Summon Mastery)
    if hb.oath in (1, 2):
        chief_a = next((c for c in hb.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
        init_free = (
            (1 if "perk.bgp_necro_mastery" in chief_a.perks else 0)
            + (1 if "perk.bgp_necro_summon_mastery" in chief_a.perks else 0)
        ) if chief_a is not None else 2
        hb.zombie_free_left = max(0, init_free - len(seen_form_zombies))
        hb.skel_free_left = max(0, init_free - len(seen_form_skels))
        hb.summon_charges_left = hb.zombie_free_left + hb.skel_free_left

    # Restore corpses if recorded (`cp[2]` is `isUsable/isEmpty` 0/1 in v4 probe or `MaxHP` >= 20 in legacy traces)
    hb.corpse_actor.fill(-1)
    hb.corpse_used.fill(0)
    rec_kind_c = str(rec.get("kind", ""))
    raw_corpses = [c for c in rec.get("corpses", "").split(";") if c and c != "none"]
    for c_str in raw_corpses:
        cp = c_str.split(",")
        cx, cy = int(cp[0]), int(cp[1])
        cp2 = int(cp[2]) if len(cp) > 2 else 95
        if cp2 == 0:
            # Occupied or already-consumed non-resurrectable corpse in v4 probe
            continue
        is_paleshot_flag = (cp2 == 1 and rec_kind_c == "scourge")
        chp = 95 if cp2 == 1 else cp2
        carm = int(cp[3]) if len(cp) > 3 else 80
        cgrd = int(cp[4]) if len(cp) > 4 else 0
        if 0 <= cx < hb.width and 0 <= cy < hb.height:
            ct = int(hb.grid_lookup[cx, cy])
            if ct >= 0:
                hb.corpse_actor[ct] = -2 if is_paleshot_flag else 9999
                hb.corpse_used[ct] = 0
                hb.corpse_max_hp[ct] = chp
                hb.corpse_armor[ct] = carm
                hb.corpse_is_guard[ct] = cgrd
    hb.rebuild_corpse_index()

    # Reconstruct TurnSequenceBar `CurrentEntities`
    hb.turn_queue.clear()
    tq_str = rec.get("tq", "none")
    if tq_str and tq_str != "none":
        for qid_s in tq_str.split(","):
            qid = int(qid_s)
            if qid in bb_id_to_uid:
                hb.turn_queue.append(bb_id_to_uid[qid])

    hb._sync_actor_arrays()
    hb.refresh_auras(force=True)
    # Recompute exact public FoW observations from live `live_vis_override` flags while preserving cumulative `discovered_ids`!
    hb.discovered_uids[0].clear()
    hb.obs_enemies[0].clear()
    live_e_uids = [uid_e for uid_e in bb_id_to_uid.values() if hb.actors[uid_e].side != 0]
    vis_e_uids = [uid_e for uid_e in live_e_uids if getattr(hb.actors[uid_e], "live_vis_override", None) is True]
    # In open daylight camp battles (`not is_night` and `>= 85%` of enemies visible), BB `actor.m.IsDiscovered` is already
    # true at battle start even if 1-2 enemies stand behind a single tree/bush (`vis=0` in live LOS).
    daylight_open_camp = (not hb.is_night) and len(live_e_uids) >= 4 and (len(vis_e_uids) * 100 >= len(live_e_uids) * 85)
    if discovered_ids is not None:
        for bb_e, uid_e in bb_id_to_uid.items():
            a_e = hb.actors[uid_e]
            if a_e.side != 0 and (getattr(a_e, "live_vis_override", None) is True or daylight_open_camp):
                discovered_ids.add(bb_e)
            if a_e.side != 0 and bb_e in discovered_ids:
                hb.discovered_uids[0].add(uid_e)
    hb.refresh_public_observations(force=True)
    if "mjoined" in rec:
        mj_b = rec.get("mjoined") == "1"
        hb._fl_melee_joined = mj_b
        hb._fl_by_side = {
            0: {"round": -1, "flat_retreat_r1_latched": False, "last_min_dist": 99, "stall_rounds": 0, "stall_broken": False, "melee_joined": mj_b, "ckey": None, "cval": None},
            1: {"round": -1, "flat_retreat_r1_latched": False, "last_min_dist": 99, "stall_rounds": 0, "stall_broken": False, "melee_joined": mj_b, "ckey": None, "cval": None},
        }

    actor_bb_id = int(rec["actor_id"])
    if actor_bb_id not in bb_id_to_uid:
        return True, True, True, "SKIP", "SKIP", "actor_not_mapped"
    actor = hb.actors[bb_id_to_uid[actor_bb_id]]

    init_ap = actor.ap
    init_ws = actor.wait_spent
    if actor.is_armed_ranged and hb.round <= 2 and init_ap < actor.ap_max and int(hb.levels[actor.tile]) >= 1:
        actor._opening_fb_round = hb.round
    main_kind = "melee"
    if actor.main is not None:
        if actor.main.is_xbow or actor.main.is_firearm:
            main_kind = "xbow"
        elif actor.main.is_throw:
            main_kind = "throw"
        elif actor.main.is_ranged:
            main_kind = "bow"

    real_bkt, rx, ry = infer_ground_truth_action(rec, next_rec, main_kind)
    # Skip trivial 0/1-AP end-of-turn slices, 0-AP weapon-swap slices, or Reforged passive stance toggles (`rf_bodyguard`)
    beh_raw = rec.get("beh", "")
    sid_raw = rec.get("skill_id", "")
    if (
        real_bkt == "rf_stance"
        or (real_bkt == "end" and init_ap <= 1)
        or beh_raw in ("SwitchTo.Ranged", "SwitchTo.Melee", "Flee")
        or actor.morale == 0
        or (beh_raw == "BGP.Frontline" and sid_raw == "BGP.Frontline" and int(rec["from_x"]) == int(rec["dest_x"]) and int(rec["from_y"]) == int(rec["dest_y"]))
    ):
        return True, True, True, "SKIP", "SKIP", "trivial_slice"

    hb.trace_actions = True
    hb.action_trace.clear()
    with hb.public_decision_mask():
        res = policy.step_turn(hb, actor)
        loops = 0
        while res is True and not hb.action_trace and loops < 4 and actor.alive and actor.ap >= 2:
            loops += 1
            res = policy.step_turn(hb, actor)

    r_dest = int(hb.grid_lookup[rx, ry]) if (0 <= rx < hb.width and 0 <= ry < hb.height) else -1

    if res == "WAIT":
        sim_bkt = "wait"
        sim_sid = "wait"
        s_dest = actor.tile
    elif hb.action_trace:
        tr0 = hb.action_trace[0]
        sim_sid = "move" if tr0["kind"] == "move" else str(tr0["skill_id"])
        sim_bkt = normalize_skill_bucket(sim_sid)
        sx, sy = tr0["dest_x"], tr0["dest_y"]
        s_dest = int(hb.grid_lookup[sx, sy]) if (0 <= sx < hb.width and 0 <= sy < hb.height) else -1
    elif res == "HOLD_END":
        sim_bkt = "end"
        sim_sid = "end"
        s_dest = actor.tile
    elif res == "END" or not res:
        if (
            not init_ws
            and actor.ap == init_ap
            and "perk.rf_decisive" not in actor.perks
            and any(hb.actors[q].alive and not hb.actors[q].is_turn_done and q != actor.uid for q in hb.turn_queue)
        ):
            sim_bkt = "wait"
            sim_sid = "wait"
        else:
            sim_bkt = "end"
            sim_sid = "end"
        s_dest = actor.tile
    else:
        sim_bkt = "other"
        sim_sid = "other"
        s_dest = actor.tile

    # 1. Fixed Gen 64 Criterion Agreement (`matched`, strictly frozen for cross-generation comparison)
    matched = False
    if real_bkt == "step_n_hit":
        # Composite step + melee hit: matches if Sim steps (`move`) or attacks toward target (`dist <= 2`)!
        if sim_bkt in ("move", "melee_attack", "crush_armor", "lash", "stun_attack"):
            matched = (r_dest < 0 or s_dest < 0) or (hb.tile_dist(r_dest, s_dest) <= 2)
    elif real_bkt == sim_bkt:
        if real_bkt in ("actives.pale_summon_zombie", "actives.pale_summon_skeleton"):
            matched = (r_dest < 0 or s_dest < 0) or (hb.tile_dist(r_dest, s_dest) <= 1)
        elif real_bkt == "actives.unleash_companion":
            matched = (r_dest < 0 or s_dest < 0) or (hb.tile_dist(r_dest, s_dest) <= 2)
        elif real_bkt == "move":
            matched = (r_dest < 0 or s_dest < 0) or (hb.tile_dist(r_dest, s_dest) <= 3)
        else:
            matched = True
    elif {real_bkt, sim_bkt} <= {
        "melee_attack", "crush_armor", "lash", "stun_attack", "actives.puncture", "actives.disarm", "actives.split_shield", "actives.knock_back"
    }:
        # Both chose a single-target melee action on an adjacent/in-range enemy
        matched = True

    # 2. Action Category Agreement (`cat_ok`: coarse tactical action family, ignoring target/tile offset)
    def _coarse_cat(bkt: str) -> str:
        if bkt in ("wait", "end", "move", "reload", "rotation"):
            return bkt
        if bkt in (
            "melee_attack", "crush_armor", "lash", "stun_attack", "melee_aoe",
            "actives.puncture", "actives.disarm", "actives.split_shield", "actives.knock_back",
        ):
            return "melee_atk"
        if bkt in ("bow_shot", "shoot_bolt", "throw_attack"):
            return "ranged_atk"
        if bkt in ("actives.shieldwall", "actives.spearwall", "actives.riposte", "actives.indomitable"):
            return "def_stance"
        return bkt

    if real_bkt == "step_n_hit":
        cat_ok = _coarse_cat(sim_bkt) in ("move", "melee_atk")
    else:
        cat_ok = _coarse_cat(real_bkt) == _coarse_cat(sim_bkt)

    # 3. Exact `(Skill, Target/DestTile)` Zero-Tolerance Agreement (`exact_ok`: dist == 0 & exact skill/bucket)
    exact_ok = False
    same_round_next = next_rec is not None and next_rec.get("round") == rec.get("round")
    next_u_map = parse_units_map(next_rec["units"]) if same_round_next and next_rec is not None else {}
    if real_bkt in ("wait", "end"):
        exact_ok = (sim_bkt == real_bkt) and (s_dest == actor.tile)
    elif real_bkt == "move":
        exact_ok = (sim_bkt == "move") and (r_dest >= 0 and s_dest == r_dest)
    elif real_bkt == "step_n_hit":
        if sim_bkt == "move" and actor_bb_id in next_u_map:
            nx_s, ny_s = int(next_u_map[actor_bb_id][3]), int(next_u_map[actor_bb_id][4])
            step_t = int(hb.grid_lookup[nx_s, ny_s]) if (0 <= nx_s < hb.width and 0 <= ny_s < hb.height) else -1
            exact_ok = (step_t >= 0 and s_dest == step_t)
        elif _coarse_cat(sim_bkt) == "melee_atk":
            exact_ok = (r_dest >= 0 and s_dest == r_dest) and (sim_sid == sid_raw or sim_bkt == normalize_skill_bucket(sid_raw, beh_raw))
    else:
        sk_exact = (sim_sid == sid_raw) or (not sid_raw.startswith("actives.") and sim_bkt == real_bkt)
        tile_exact = (r_dest < 0 and s_dest == actor.tile) or (r_dest >= 0 and s_dest == r_dest)
        exact_ok = bool(sk_exact and tile_exact)

    sx_out = int(hb.pos_x[s_dest]) if s_dest >= 0 else -1
    sy_out = int(hb.pos_y[s_dest]) if s_dest >= 0 else -1
    real_beh = rec.get("beh", "")
    detail = (
        f"R{rec['round']}{'(P2)' if init_ws else '(P1)'} "
        f"{actor.cls}#s{rec.get('slot','-1')}@({rec['from_x']},{rec['from_y']}) ap={init_ap} "
        f"| Real={real_bkt}@({rx},{ry})[{real_beh}/{rec['skill_id']}] vs Sim={sim_bkt}@({sx_out},{sy_out})[{sim_sid}]"
    )
    return matched, cat_ok, exact_ok, real_bkt, sim_bkt, detail


def update_waited_ids_between_records(prev_rec: dict, cur_rec: dict, waited_ids: Set[int]):
    """Detect all units (allied + enemy) that spent their Wait action between `prev_rec` and `cur_rec`."""
    if prev_rec.get("round") != cur_rec.get("round"):
        waited_ids.clear()
        return
    prev_tq = [int(x) for x in prev_rec.get("tq", "").split(",") if x and x != "none"]
    cur_tq = [int(x) for x in cur_rec.get("tq", "").split(",") if x and x != "none"]
    cur_pos = {bid: idx for idx, bid in enumerate(cur_tq)}
    # Any unit `u` in `cur_tq` that used to appear BEFORE some other surviving `v` in `prev_tq`,
    # and now appears AFTER `v` in `cur_tq`, spent its Wait action!
    common = [bid for bid in prev_tq if bid in cur_pos]
    for i, u in enumerate(common):
        for v in common[i + 1:]:
            if cur_pos[u] > cur_pos[v]:
                waited_ids.add(u)
                break


def run_replay(
    trace_files: List[pathlib.Path],
    params_override: Optional[Dict[str, float]] = None,
    ground_truth_jsonl: Optional[pathlib.Path] = None,
):
    snaps = load_all_snapshots()
    gt_snaps_by_key: Dict[Tuple[str, str], dict] = {}
    if ground_truth_jsonl is not None and ground_truth_jsonl.exists():
        from tools.headless_bb import physics_audit as _pa
        raw_gt = [json.loads(ln) for ln in ground_truth_jsonl.read_text("utf-8").splitlines() if ln.strip()]
        by_b_gt: Dict[Tuple[str, int], List[dict]] = defaultdict(list)
        for rg in raw_gt:
            by_b_gt[(str(rg.get("_run", "")), int(rg.get("b", 1)))].append(rg)
        fb_gt = _pa._load_fallback_snapshots()
        for (rn_g, bi_g), rg_list in by_b_gt.items():
            init_g = next((x for x in rg_list if x["_kind"] == "INIT"), None)
            initm_g = [x for x in rg_list if x["_kind"] == "INITM"]
            inita_g = [x for x in rg_list if x["_kind"] == "INITA"]
            if init_g and inita_g:
                sg = _pa.build_snap_from_inita(init_g, initm_g, inita_g, (rn_g, bi_g))
                fb_s = fb_gt.get((rn_g, bi_g))
                if fb_s:
                    for fk in ("templates", "oath", "corpsePool", "terrain"):
                        if fk in fb_s:
                            sg[fk] = fb_s[fk]
                if rn_g == "mirror_noble19_nomad20" and bi_g == 1:
                    gt_snaps_by_key[("mirror", "Noble19")] = sg
                elif rn_g == "mirror_noble19_nomad20" and bi_g == 2:
                    gt_snaps_by_key[("mirror", "Nomad20")] = sg
                elif rn_g == "scourge_ancient16":
                    gt_snaps_by_key[("scourge", "Ancient16")] = sg
                elif rn_g == "champ_barbarian18":
                    gt_snaps_by_key[("champ", "Barbarian18")] = sg
                elif rn_g == "player1_noble19":
                    gt_snaps_by_key[("player1", "Noble19")] = sg
                elif rn_g == "early_test1201":
                    gt_snaps_by_key[("early", "early_test1201")] = sg
                    gt_snaps_by_key[("scourge", "Necro19")] = sg
    p = dict(DEFAULT_CROWN_PARAMS)
    if BEST_PARAMS_FILE.exists():
        p.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
    if params_override:
        p.update(params_override)
    pol = CrownJewelsAutopilotPolicy(p)

    tot_n = 0
    tot_ok = 0
    tot_cat_ok = 0
    tot_exact_ok = 0
    by_kind: Dict[str, List[Tuple[bool, bool, bool]]] = defaultdict(list)
    mismatches_log: List[str] = []

    for tf in trace_files:
        if not tf.exists():
            print(f"[WARN] Trace file missing: {tf}")
            continue
        all_records = [json.loads(line) for line in tf.read_text("utf-8").splitlines() if line.strip()]
        if not all_records:
            continue
        # Group multi-battle trace files by `(kind, camp)` preserving chronological order
        groups: Dict[Tuple[str, str], List[dict]] = defaultdict(list)
        group_order: List[Tuple[str, str]] = []
        fn_lo = tf.name.lower()
        for r0 in all_records:
            gk = str(r0.get("kind", "mirror"))
            if "player1" in fn_lo and gk not in ("mirror", "scourge", "champ"):
                gk = "player1"
            gc = str(r0.get("camp", ""))
            gkey = (gk, gc)
            if gkey not in groups:
                group_order.append(gkey)
            groups[gkey].append(r0)

        for gk, rec_camp in group_order:
            records = groups[(gk, rec_camp)]
            kind = gk
            if kind == "scourge" and "player1" in fn_lo:
                kind = "player1"
            if rec_camp and any(k.startswith(f"{kind}_{rec_camp}_") for k in snaps):
                camp_hint = rec_camp
            elif rec_camp and any(k.startswith(f"player1_{rec_camp}_") for k in snaps) and "player1" in fn_lo:
                kind = "player1"
                camp_hint = rec_camp
            elif "nomad" in fn_lo:
                camp_hint = "Nomad20" if any(k.startswith(f"{kind}_Nomad20_") for k in snaps) else "Nomad22"
            elif "ancient" in fn_lo:
                camp_hint = "Ancient15" if ("_tr_" in fn_lo and any(k.startswith(f"{kind}_Ancient15_") for k in snaps)) else ("Ancient16" if any(k.startswith(f"{kind}_Ancient16_") for k in snaps) else "Ancient15")
            elif "barbarian" in fn_lo or "barb" in fn_lo:
                camp_hint = "Barbarian16" if ("_tr_" in fn_lo and any(k.startswith(f"{kind}_Barbarian16_") for k in snaps)) else ("Barbarian18" if any(k.startswith(f"{kind}_Barbarian18_") for k in snaps) else "Barbarian16")
            elif "orc" in fn_lo:
                camp_hint = "Orc16" if ("_tr_" in fn_lo and any(k.startswith(f"{kind}_Orc16_") for k in snaps)) else ("Orc17" if any(k.startswith(f"{kind}_Orc17_") for k in snaps) else "Orc16")
            elif "necro" in fn_lo:
                camp_hint = "Necro18" if ("_tr_" in fn_lo and any(k.startswith(f"{kind}_Necro18_") for k in snaps)) else ("Necro19" if any(k.startswith(f"{kind}_Necro19_") for k in snaps) else "Necro18")
            elif "goblin" in fn_lo:
                camp_hint = "Goblin22"
            elif "southern" in fn_lo:
                camp_hint = "Southern18"
            elif "_tr_" in fn_lo and any(k.startswith(f"{kind}_Noble17_") for k in snaps):
                camp_hint = "Noble17"
            elif any(k.startswith(f"{kind}_Noble19_") for k in snaps):
                camp_hint = "Noble19"
            elif any(k.startswith(f"{kind}_Noble17_") for k in snaps):
                camp_hint = "Noble17"
            elif any(k.startswith(f"{kind}_Noble18_") for k in snaps):
                camp_hint = "Noble18"
            else:
                camp_hint = "Noble20"
            if "early" in fn_lo and ("early", "early_test1201") in gt_snaps_by_key:
                kind = "early"
                camp_hint = "early_test1201"
            if (kind, camp_hint) in gt_snaps_by_key:
                snap = gt_snaps_by_key[(kind, camp_hint)]
                persistent_map = {int(a["id"]): idx for idx, a in enumerate(snap["actors"])}
            else:
                try:
                    snap = find_snap_for_kind(snaps, kind, camp_hint=camp_hint)
                except KeyError as exc:
                    print(f"[WARN] Skipping {tf.name} ({kind}:{camp_hint}): {exc}")
                    continue
                persistent_map = build_persistent_uid_map(snap, records)
            waited_ids: Set[int] = set()
            seen_z: Set[int] = set()
            seen_s: Set[int] = set()
            unleashed_dogs: Set[int] = set()
            discovered_ids: Set[int] = set()
            used_rally_ids: Set[int] = set()
            wep_modes: Dict[int, str] = {}
            throws_used: Dict[int, int] = defaultdict(int)

            for idx, rec in enumerate(records):
                if idx > 0:
                    if records[idx - 1].get("round") != rec.get("round"):
                        used_rally_ids.clear()
                    update_waited_ids_between_records(records[idx - 1], rec, waited_ids)
                aid_cur = int(rec["actor_id"])
                sid_cur = rec.get("skill_id", "")
                beh_cur = rec.get("beh", "")
                if sid_cur in ("actives.throw_javelin", "actives.throw_axe", "actives.throw_spear", "actives.throw_balls"):
                    wep_modes[aid_cur] = "throw"
                elif sid_cur in ("actives.shoot_bolt", "actives.reload_bolt", "actives.quick_shot", "actives.aimed_shot", "actives.rf_take_aim"):
                    wep_modes[aid_cur] = "proj"
                elif sid_cur in PRIMARY_MELEE_SKILLS:
                    wep_modes[aid_cur] = "melee"
                next_rec = records[idx + 1] if (idx + 1 < len(records)) else None
                ok, cat_ok, exact_ok, rb, sb, det = sync_and_eval_record(
                    snap, rec, next_rec, pol, persistent_map, waited_ids, seen_z, seen_s, unleashed_dogs, wep_modes, throws_used, discovered_ids, used_rally_ids
                )
                if sid_cur in ("actives.throw_javelin", "actives.throw_axe", "actives.throw_spear", "actives.throw_balls"):
                    throws_used[aid_cur] += 2
                if sid_cur == "actives.unleash_companion":
                    unleashed_dogs.add(aid_cur)
                if sid_cur == "actives.rally_the_troops":
                    used_rally_ids.add(aid_cur)
                if beh_cur == "SwitchTo.Ranged":
                    wep_modes[aid_cur] = "proj"
                elif beh_cur == "SwitchTo.Melee":
                    wep_modes[aid_cur] = "melee"
                if rb == "SKIP":
                    continue
                tot_n += 1
                if ok:
                    tot_ok += 1
                else:
                    mismatches_log.append(f"  [{kind}:{camp_hint}] {det}")
                if cat_ok:
                    tot_cat_ok += 1
                if exact_ok:
                    tot_exact_ok += 1
                by_kind[f"{kind}:{camp_hint}"].append((ok, cat_ok, exact_ok))

    overall_pct = (tot_ok / max(1, tot_n)) * 100.0
    cat_pct = (tot_cat_ok / max(1, tot_n)) * 100.0
    exact_pct = (tot_exact_ok / max(1, tot_n)) * 100.0
    print(
        f"\n=== Round 1-4 First-Step Action-Trace Replay Audit (Fixed N={tot_n}) ===\n"
        f"  1) Action Category Agreement       (动作大类):       {tot_cat_ok:3d}/{tot_n:3d} = {cat_pct:5.1f}%\n"
        f"  2) Fixed Gen64 Criterion Agreement (固定判据):       {tot_ok:3d}/{tot_n:3d} = {overall_pct:5.1f}%\n"
        f"  3) Exact Skill+Target+Tile (d==0)  (精确技能/落点):  {tot_exact_ok:3d}/{tot_n:3d} = {exact_pct:5.1f}%"
    )
    for k, arr in sorted(by_kind.items()):
        n_k = max(1, len(arr))
        c_sum = sum(1 for x in arr if x[1])
        f_sum = sum(1 for x in arr if x[0])
        e_sum = sum(1 for x in arr if x[2])
        print(
            f"  Gate [{k:<18}]: Cat={c_sum:3d}/{len(arr):3d} ({c_sum/n_k*100:5.1f}%) "
            f"| Fixed={f_sum:3d}/{len(arr):3d} ({f_sum/n_k*100:5.1f}%) "
            f"| Exact={e_sum:3d}/{len(arr):3d} ({e_sum/n_k*100:5.1f}%)"
        )
    if mismatches_log:
        print(f"\n--- Top Mismatches ({len(mismatches_log)} total) ---")
        for m in mismatches_log[:50]:
            print(m)
    return {
        "n": tot_n,
        "cat_ok": tot_cat_ok,
        "cat_pct": round(cat_pct, 2),
        "fixed_ok": tot_ok,
        "fixed_pct": round(overall_pct, 2),
        "exact_ok": tot_exact_ok,
        "exact_pct": round(exact_pct, 2),
    }


def capture_traces():
    py = r"D:\Anaconda3\python.exe"
    cmds = [
        [
            py, "-X", "utf8", "-u", str(BENCH_TOOLS_DIR / "ai_mirror_bench.py"),
            "--tag", "tr_mirror_s101", "--camps", "Noble17", "--modes", "NEW",
            "--seeds", "101", "--max-rounds", "5", "--speed", "60", "--batch-size", "3", "--trace-actions",
        ],
        [
            py, "-X", "utf8", "-u", str(BENCH_TOOLS_DIR / "ai_mirror_bench.py"),
            "--tag", "tr_mirror_nomad_s101", "--camps", "Nomad20", "--modes", "NEW",
            "--seeds", "101", "--max-rounds", "5", "--speed", "60", "--batch-size", "3", "--trace-actions",
        ],
        [
            py, "-X", "utf8", "-u", str(BENCH_TOOLS_DIR / "ai_bench_runner.py"),
            "--tag", "tr_champ_s101", "--save", "AI_7_Champion", "--camps", "Noble17", "--modes", "NEW",
            "--seeds", "101", "--max-rounds", "5", "--speed", "60", "--batch-size", "3", "--trace-actions",
        ],
        [
            py, "-X", "utf8", "-u", str(BENCH_TOOLS_DIR / "ai_bench_runner.py"),
            "--tag", "tr_scourge_s101", "--save", "AI      _7            ", "--camps", "Noble17", "--modes", "NEW",
            "--seeds", "101", "--max-rounds", "5", "--speed", "60", "--batch-size", "3", "--trace-actions",
        ],
        [
            py, "-X", "utf8", "-u", str(BENCH_TOOLS_DIR / "ai_bench_runner.py"),
            "--tag", "tr_scourge_ancient_s101", "--save", "AI      _7            ", "--camps", "Ancient15", "--modes", "NEW",
            "--seeds", "101", "--max-rounds", "5", "--speed", "60", "--batch-size", "3", "--trace-actions",
        ],
        [
            py, "-X", "utf8", "-u", str(BENCH_TOOLS_DIR / "ai_bench_runner.py"),
            "--tag", "tr_scourge_nomad_s101", "--save", "AI      _7            ", "--camps", "Nomad20", "--modes", "NEW",
            "--seeds", "101", "--max-rounds", "5", "--speed", "60", "--batch-size", "3", "--trace-actions",
        ],
    ]
    for cmd in cmds:
        print("Running capture:", " ".join(cmd), flush=True)
        subprocess.run(cmd, check=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--capture", action="store_true", help="Capture fresh Round 1-4 traces on seed=101 from BattleBrothers.exe")
    ap.add_argument("--no-pale-parity", action="store_true", help="Ablate pale_formation_parity=0.0")
    ap.add_argument("--traces", nargs="*", help="Explicit trace JSONL files to replay instead of default BENCH_TOOLS_DIR set")
    ap.add_argument("--ground-truth-snaps", type=str, default="", help="Reconstruct exact zero-drift INIT/INITM/INITA snapshots from phys_ground_truth JSONL")
    ap.add_argument("--physics-audit", type=str, default="", help="Run offline physics audit against a captured phys_ground_truth JSONL")
    args = ap.parse_args()

    if args.physics_audit:
        from tools.headless_bb.physics_audit import audit_physics_jsonl
        audit_physics_jsonl(pathlib.Path(args.physics_audit))
        if not args.traces:
            return

    if args.capture:
        capture_traces()

    if args.traces:
        files = [pathlib.Path(f) for f in args.traces]
    else:
        files = [
            BENCH_TOOLS_DIR / "trace_tr_mirror_s101.jsonl",
            BENCH_TOOLS_DIR / "trace_tr_mirror_nomad_s101.jsonl",
            BENCH_TOOLS_DIR / "trace_tr_champ_s101.jsonl",
            BENCH_TOOLS_DIR / "trace_tr_scourge_s101.jsonl",
            BENCH_TOOLS_DIR / "trace_tr_scourge_ancient_s101.jsonl",
            BENCH_TOOLS_DIR / "trace_tr_scourge_nomad_s101.jsonl",
        ]
    files = [f for f in files if f.exists()]
    ov = {"pale_formation_parity": 0.0} if args.no_pale_parity else None
    gt_p = pathlib.Path(args.ground_truth_snaps) if args.ground_truth_snaps else (pathlib.Path(args.physics_audit) if args.physics_audit else None)
    run_replay(files, params_override=ov, ground_truth_jsonl=gt_p)


if __name__ == "__main__":
    main()
