#!/usr/bin/env python3
"""Gen 84 Cross-Origin PvE Dataset & Benchmark Builder.

Supports:
  - `dev96` (`snapshots_dev_gen84.json`):
      Base `Dev-48` (`snapshots_dev_cross_origin_gen83.json`) + 48 unseen high-pressure dev maps
      (6 origins x 8: 24 Orcs, 12 Undead [6 Ancient Phalanx + 6 Necro/FallenHero], 12 Nomads/Nobles),
      independent seed range `28101+`, `TRAIN_SEEDS` enemy pool, strict `MD5 overlap == 0`.
  - `train84` (`snapshots_train_gen84.json`):
      Balanced 6-origin training supplement (6 origins x 36 = 216 battles, Early/Mid/Late + Orcs/AncientPhalanx/Necro),
      independent seed range `26101+`, `TRAIN_SEEDS` enemy pool, strict `MD5 overlap == 0` vs ALL protected & Dev sets.
  - `blind300` (`snapshots_blind_cross_origin_gen84.json`):
      ONLY generated in Stage 4 after full weight/hyperparameter freeze!
      Fixed-difficulty 6 origins x 50 = 300 battles (Early 15 / Mid 20 / Late 15 + 15 TransferPhalanx),
      independent seed range `39101+`, `HOLDOUT_SEEDS` enemy pool, strict `MD5 overlap == 0` vs ALL prior files.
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
    ORIGIN_TIER_CAMPS,
    _extract_pale_player_templates,
    build_davkul_roster,
    build_gen83_enemy_camp,
    build_gladiators_roster,
    build_lone_wolf_roster,
    build_mercenaries_roster,
    build_peasant_roster,
    place_pale_roster,
)
from tools.headless_bb.build_living_track_b import (
    HOLDOUT_SEEDS,
    TRAIN_SEEDS,
    _extract_split_enemy_pool,
    _gen_living_b_map,
    _map_md5,
    _pick_tiles,
)
from tools.headless_bb.build_track_d import _clone_enemy

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def build_gen84_enemy_camp(
    camp: str,
    tiles: List[Tuple[int, int]],
    start_uid: int,
    epool: Dict[str, dict],
) -> Tuple[List[dict], str]:
    """Extended enemy camps adding Ancient Undead Phalanx + Priest camps while preserving all Gen 83 fixed-difficulty camps."""
    out: List[dict] = []

    def _add(cls_list: List[str]):
        for c in cls_list:
            if len(out) >= len(tiles):
                break
            proto = epool.get(c)
            if proto is None:
                proto = next((v for k, v in epool.items() if c.split("_")[0] in k), next(iter(epool.values())))
            out.append(_clone_enemy(proto, start_uid + len(out), tiles[len(out)]))

    if camp == "Ancient_M13":
        _add(
            ["skeleton_medium"] * 4
            + ["rf_skeleton_decanus"] * 1
            + ["skeleton_medium_polearm"] * 4
            + ["rf_skeleton_medium_elite"] * 2
            + ["skeleton_heavy"] * 1
            + ["skeleton_priest"] * 1
        )
        return out, "Undead"
    if camp == "Ancient_L16":
        _add(
            ["rf_skeleton_medium_elite"] * 4
            + ["rf_skeleton_decanus"] * 2
            + ["rf_skeleton_medium_elite_polearm"] * 4
            + ["rf_skeleton_heavy_elite"] * 3
            + ["rf_skeleton_legatus"] * 1
            + ["skeleton_priest"] * 2
        )
        return out, "Undead"
    if camp == "Ancient_PeasL18":
        _add(
            ["rf_skeleton_medium_elite"] * 5
            + ["rf_skeleton_decanus"] * 2
            + ["rf_skeleton_medium_elite_polearm"] * 5
            + ["rf_skeleton_heavy_elite"] * 3
            + ["rf_skeleton_legatus"] * 1
            + ["skeleton_priest"] * 2
        )
        return out, "Undead"
    return build_gen83_enemy_camp(camp, tiles, start_uid, epool)


def _load_prior_md5s(exclude_paths: Tuple[pathlib.Path, ...] = ()) -> Tuple[set, int]:
    excl = {p.resolve() for p in exclude_paths}
    prior_md5s = set()
    prior_files = 0
    for pf in sorted(DATA_DIR.glob("snapshots_*.json")):
        if pf.resolve() in excl:
            continue
        d = json.loads(pf.read_text("utf-8"))
        prior_md5s |= {_map_md5(s) for s in d.get("snapshots", {}).values()}
        prior_files += 1
    return prior_md5s, prior_files


def _build_player_side(
    origin: str,
    tier: str,
    p_tiles: List[Tuple[int, int]],
    pale_tmpls: Dict[str, dict],
    ti: int,
    oi: int,
    use_transfer: bool = False,
) -> Tuple[List[dict], dict, int, int]:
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
    return p_actors, templates, oath, corpse_pool


def build_dev96() -> dict:
    """Build Dev-96 (`snapshots_dev_gen84.json`): Dev-48 + 48 unseen high-pressure dev maps (24 Orc, 12 Undead, 12 Nomad/Noble)."""
    dev48_path = DATA_DIR / "snapshots_dev_cross_origin_gen83.json"
    out_path = DATA_DIR / "snapshots_dev_gen84.json"
    assert dev48_path.exists(), f"Missing Dev-48 bundle: {dev48_path}"

    dev48_bundle = json.loads(dev48_path.read_text("utf-8"))
    base_snaps: Dict[str, dict] = copy.deepcopy(dev48_bundle["snapshots"])
    assert len(base_snaps) == 48, f"Expected 48 base Dev snaps, got {len(base_snaps)}"

    # Check ALL 45 prior files for the 48 new maps (so new 48 have 0 overlap with EVERYTHING including Dev-48)
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))
    # Also check all 44 non-Dev48 files for the full 96 snaps
    protected_no_dev48_md5s, protected_no_dev48_files = _load_prior_md5s(exclude_paths=(out_path, dev48_path))

    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, TRAIN_SEEDS)
    pale_tmpls = _extract_pale_player_templates(TRAIN_SEEDS)

    # 6 origins x 8 new high-pressure battles:
    # Per origin: 4 Orcs (2 mid, 2 late), 2 Undead (1 Ancient Phalanx + 1 Necro/Zombie), 1 Nomad, 1 Noble
    new_snaps: Dict[str, dict] = {}
    new_md5s = set()
    seq_global = 0

    for oi, origin in enumerate(ALL_SIX_ORIGINS):
        is_peas = origin == "PeasantMilitia"
        schedule: List[Tuple[str, str, str]] = [
            ("mid", "Orc_PeasM15" if is_peas else "Orc_M11", "hills"),
            ("mid", "Orc_PeasM15" if is_peas else "Orc_M11", "plains"),
            ("late", "Orc_PeasL18" if is_peas else "Orc_L15", "hills"),
            ("late", "Orc_PeasL18" if is_peas else "Orc_L15", "plains"),
            ("mid", "Ancient_M13", "hills"),
            ("late", "Ancient_PeasL18" if is_peas else "Necro_L17", "plains"),
            ("late" if oi % 2 == 0 else "mid", "Nomad_L15" if oi % 2 == 0 else "Nomad_M13", "desert"),
            ("late" if oi % 2 == 1 else "mid", ("Noble_PeasL18" if is_peas else "Noble_L16") if oi % 2 == 1 else "Noble_M12", "plains"),
        ]
        # Ensure exact 6 Ancient + 6 Necro across the 6 origins (3 Ancient_M13 + 3 Ancient_L16 + 3 Undead_M14 + 3 Necro_L17)
        if oi % 2 == 1:
            schedule[4] = ("mid", "Undead_M14", "hills")
            schedule[5] = ("late", "Ancient_PeasL18" if is_peas else "Ancient_L16", "plains")

        for ti, (tier, camp_name, theme_pref) in enumerate(schedule):
            seq_global += 1
            sd = 28100 + seq_global  # 28101..28148
            salt = 0
            while True:
                rng = random.Random(
                    int(hashlib.sha256(f"g84:dev96:{origin}:{tier}:{camp_name}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
                )
                smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                m_md5 = _map_md5({"map": smap})
                if m_md5 not in all_prior_md5s and m_md5 not in new_md5s:
                    new_md5s.add(m_md5)
                    break
                salt += 1

            p_tiles = _pick_tiles(smap, "P", 18, rng)
            e_tiles = _pick_tiles(smap, "E", 20, rng)
            p_actors, templates, oath, corpse_pool = _build_player_side(origin, tier, p_tiles, pale_tmpls, ti, oi, False)
            e_actors, enemy_family = build_gen84_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
            form_name = (
                f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}"
                if origin == "PaleSovereign"
                else f"{origin}_{tier}_Std"
            )
            key = f"g84_dev_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
            new_snaps[key] = {
                "key": key,
                "kind": "g84_dev",
                "split": "dev96",
                "origin": origin,
                "campaign": f"G84_DevHighPressure_{origin}_{tier}_{(ti % 2) + 1}",
                "formation": form_name,
                "enemy_family": enemy_family,
                "terrain": tname,
                "difficulty": tier,
                "opponent_policy": "VanillaReforgedPolicy",
                "is_mirror": False,
                "camp": camp_name,
                "seed": sd,
                "oath": oath,
                "corpsePool": corpse_pool,
                "templates": templates,
                "map": smap,
                "actors": p_actors + e_actors,
            }

    snaps = {}
    snaps.update(base_snaps)
    snaps.update(new_snaps)
    assert len(snaps) == 96, f"Expected 96 Dev snaps, got {len(snaps)}"

    full_md5s = {_map_md5(s) for s in snaps.values()}
    assert len(full_md5s) == 96, "Duplicate maps inside Dev-96!"
    assert len(new_md5s & all_prior_md5s) == 0, "MD5 overlap in new 48 Dev maps!"
    assert len(full_md5s & protected_no_dev48_md5s) == 0, "MD5 overlap between Dev-96 and protected datasets!"

    fam_counts_new = Counter(s["enemy_family"] for s in new_snaps.values())
    fam_counts_all = Counter(s["enemy_family"] for s in snaps.values())
    orig_counts_all = Counter(s["origin"] for s in snaps.values())
    assert fam_counts_new["Orcs"] == 24
    assert fam_counts_new["Undead"] == 12
    assert fam_counts_new["Nomads"] + fam_counts_new["Nobles"] == 12

    bundle = {
        "version": "gen84_cross_origin_dev96_v1",
        "split": "dev96",
        "sealed_blind": False,
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "base_dev48_count": len(base_snaps),
        "new_high_pressure_count": len(new_snaps),
        "checked_prior_files": all_prior_files,
        "checked_protected_files_excl_dev48": protected_no_dev48_files,
        "unique_map_md5_count": len(full_md5s),
        "prior_overlap_md5_count": 0,
        "new48_family_counts": dict(fam_counts_new),
        "all96_family_counts": dict(fam_counts_all),
        "all96_origin_counts": dict(orig_counts_all),
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 84 [dev96] bundle: count={len(snaps)} (base48 + new48) | "
        f"new48_fam={dict(fam_counts_new)} | all96_fam={dict(fam_counts_all)} | "
        f"unique_maps={len(full_md5s)} | prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def build_train84() -> dict:
    """Build 6-origin balanced training supplement (`snapshots_train_gen84.json`) with Orcs & Ancient Undead coverage."""
    out_path = DATA_DIR / "snapshots_train_gen84.json"
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))

    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, TRAIN_SEEDS)
    pale_tmpls = _extract_pale_player_templates(TRAIN_SEEDS)

    snaps: Dict[str, dict] = {}
    used_md5s = set()

    # 6 origins x 36 = 216 training maps (Early 8, Mid 14, Late 14; heavy Orc + Ancient/Necro coverage)
    for oi, origin in enumerate(ALL_SIX_ORIGINS):
        is_peas = origin == "PeasantMilitia"
        tier_sched: List[Tuple[str, List[Tuple[str, str]], int]] = [
            ("early", ORIGIN_TIER_CAMPS[(origin, "early")], 8),
            (
                "mid",
                ORIGIN_TIER_CAMPS[(origin, "mid")]
                + [
                    ("Orc_PeasM15" if is_peas else "Orc_M11", "hills"),
                    ("Orc_PeasM15" if is_peas else "Orc_M11", "plains"),
                    ("Ancient_M13", "hills"),
                    ("Undead_M14", "plains"),
                ],
                14,
            ),
            (
                "late",
                ORIGIN_TIER_CAMPS[(origin, "late")]
                + [
                    ("Orc_PeasL18" if is_peas else "Orc_L15", "hills"),
                    ("Orc_PeasL18" if is_peas else "Orc_L15", "plains"),
                    ("Ancient_PeasL18" if is_peas else "Ancient_L16", "hills"),
                    ("Necro_L17", "plains"),
                ],
                14,
            ),
        ]
        seq_idx = 0
        for tier, camp_list, n_need in tier_sched:
            for ti in range(n_need):
                seq_idx += 1
                sd = 26100 + oi * 100 + seq_idx
                camp_name, theme_pref = camp_list[ti % len(camp_list)]
                salt = 0
                while True:
                    rng = random.Random(
                        int(hashlib.sha256(f"g84:train84:{origin}:{tier}:{camp_name}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
                    )
                    smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                    m_md5 = _map_md5({"map": smap})
                    if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                        used_md5s.add(m_md5)
                        break
                    salt += 1
                p_tiles = _pick_tiles(smap, "P", 18, rng)
                e_tiles = _pick_tiles(smap, "E", 20, rng)
                p_actors, templates, oath, corpse_pool = _build_player_side(origin, tier, p_tiles, pale_tmpls, ti, oi, False)
                e_actors, enemy_family = build_gen84_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                form_name = (
                    f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}"
                    if origin == "PaleSovereign"
                    else f"{origin}_{tier}_Std"
                )
                key = f"g84_train_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": "g84_train",
                    "split": "train84",
                    "origin": origin,
                    "campaign": f"G84_TrainGroup_{origin}_{tier}_{(ti % 2) + 1}",
                    "formation": form_name,
                    "enemy_family": enemy_family,
                    "terrain": tname,
                    "difficulty": tier,
                    "opponent_policy": "VanillaReforgedPolicy",
                    "is_mirror": False,
                    "camp": camp_name,
                    "seed": sd,
                    "oath": oath,
                    "corpsePool": corpse_pool,
                    "templates": templates,
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    assert len(used_md5s & all_prior_md5s) == 0
    bundle = {
        "version": "gen84_cross_origin_train84_v1",
        "split": "train84",
        "sealed_blind": False,
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "checked_prior_files": all_prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "family_counts": dict(Counter(s["enemy_family"] for s in snaps.values())),
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 84 [train84] bundle: count={len(snaps)} | fam={bundle['family_counts']} | "
        f"prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def build_blind300_gen84() -> dict:
    """STRICT ONE-SHOT Stage 4 Blind 300 (`snapshots_blind_cross_origin_gen84.json`), fixed difficulty matching Gen 83."""
    out_path = DATA_DIR / "snapshots_blind_cross_origin_gen84.json"
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))

    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, HOLDOUT_SEEDS)
    pale_tmpls = _extract_pale_player_templates(HOLDOUT_SEEDS)

    tier_counts = [("early", 15), ("mid", 20), ("late", 15)]
    seed_base = 39100  # 39101+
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
                use_transfer = (tier == "late" and ti >= n_need - 3 and origin != "PaleSovereign")
                salt = 0
                while True:
                    rng = random.Random(
                        int(hashlib.sha256(f"g84:blind300:{origin}:{tier}:{camp_name}:{sd}:849000:{salt}".encode()).hexdigest()[:8], 16)
                    )
                    smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                    m_md5 = _map_md5({"map": smap})
                    if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                        used_md5s.add(m_md5)
                        break
                    salt += 1

                p_tiles = _pick_tiles(smap, "P", 18, rng)
                e_tiles = _pick_tiles(smap, "E", 20, rng)
                p_actors, templates, oath, corpse_pool = _build_player_side(origin, tier, p_tiles, pale_tmpls, ti, oi, use_transfer)
                e_actors, enemy_family = build_gen83_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                form_name = (
                    f"{origin}_{tier}_TransferPhalanx"
                    if use_transfer
                    else (
                        f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}"
                        if origin == "PaleSovereign"
                        else f"{origin}_{tier}_Std"
                    )
                )
                key = f"g84_blind300_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": "g84_blind300",
                    "split": "blind300_gen84",
                    "origin": origin,
                    "campaign": f"G84_Blind300Group_{origin}_{tier}_{(ti % 2) + 1}",
                    "formation": form_name,
                    "enemy_family": enemy_family,
                    "terrain": tname,
                    "difficulty": tier,
                    "opponent_policy": "VanillaReforgedPolicy",
                    "is_mirror": False,
                    "camp": camp_name,
                    "seed": sd,
                    "oath": oath,
                    "corpsePool": corpse_pool,
                    "templates": templates,
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    assert len(used_md5s & all_prior_md5s) == 0, "FATAL MD5 overlap in blind300_gen84!"
    assert len(snaps) == 300
    bundle = {
        "version": "gen84_cross_origin_blind300_v1",
        "split": "blind300_gen84",
        "sealed_blind": True,
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "checked_prior_files": all_prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "family_counts": dict(Counter(s["enemy_family"] for s in snaps.values())),
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 84 [blind300] bundle: count={len(snaps)} | fam={bundle['family_counts']} | "
        f"prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=["dev96", "train84", "blind300"], required=True)
    args = ap.parse_args()
    if args.split == "dev96":
        build_dev96()
    elif args.split == "train84":
        build_train84()
    else:
        build_blind300_gen84()


if __name__ == "__main__":
    main()
