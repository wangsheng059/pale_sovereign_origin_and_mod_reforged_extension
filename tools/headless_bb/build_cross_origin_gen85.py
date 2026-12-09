#!/usr/bin/env python3
"""Gen 85 Cross-Origin PvE Dataset & Benchmark Builder.

Key Gen 85 roster & data hygiene upgrades over Gen 83/84 (without touching frozen historical sets):
  - Fixes `Gladiators_mid` (`[:8] + [9]`) so `GladBanner` is never sliced off in 9-man mid-game squads.
  - Adds a realistic living Bannerman retainer (`_w_banner()` + `perk.rally_the_troops` + `perk.fortified_mind`)
    to `PaleSovereign` mid & late rosters (reflecting real player Bannerman habits & activating 4-hex Banner aura).
  - Strictly verifies `MD5 overlap == 0` against ALL prior `snapshots_*.json` bundles in `data/`.

Splits:
  - `train85`  (`snapshots_train_gen85.json`):
      216 balanced battles (6 origins x 36, Early 8 / Mid 14 / Late 14), seeds `36101+`, `TRAIN_SEEDS`.
  - `dev96`    (`snapshots_dev_gen85.json`):
      96 unseen Bannerman-verified dev battles (6 origins x 16 across all 6 enemy families incl. Orcs & Ancient Phalanx),
      seeds `38101+`, `TRAIN_SEEDS`, separate campaign/formation groups.
  - `blind300` (`snapshots_blind_cross_origin_gen85.json`):
      STRICT ONE-SHOT Stage 4 blind test ONLY (generated ONLY after Stage 3 weight freeze!),
      300 battles (6 origins x 50: Early 15 / Mid 20 / Late 15 + 15 TransferPhalanx), seeds `49101+`, `HOLDOUT_SEEDS`.
"""
from __future__ import annotations

import argparse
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
    _adjust_built_actor,
    _extract_pale_player_templates,
    build_davkul_roster,
    build_gen83_enemy_camp,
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
from tools.headless_bb.build_living_track_b import (
    HOLDOUT_SEEDS,
    TRAIN_SEEDS,
    _extract_split_enemy_pool,
    _gen_living_b_map,
    _map_md5,
    _pick_tiles,
    build_living_b_glad_elite_12,
)
from tools.headless_bb.build_track_d import (
    _build_actor,
    _t_net,
    _w_banner,
    _w_battle_whip,
)

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def _has_player_banner(actors: List[dict]) -> bool:
    for a in actors:
        if a.get("side") != "P":
            continue
        it = a.get("items", {})
        main = it.get("main") if isinstance(it, dict) else None
        if isinstance(main, dict):
            mid = str(main.get("id", "")).lower()
            mcls = str(main.get("cls", "")).lower()
            if "banner" in mid or "standard" in mid or "banner" in mcls or "standard" in mcls:
                return True
    return False


def _build_gladiators_roster_g85(tier: str, tiles: List[Tuple[int, int]], transfer: bool = False) -> List[dict]:
    """Gen 85 Gladiators roster preserving `GladBanner` in the 9-man Mid squad."""
    if tier == "mid":
        base12 = build_living_b_glad_elite_12(tiles[:12])
        ban_idx = next((idx for idx, a in enumerate(base12) if _has_player_banner([a])), 9)
        if ban_idx < 9:
            picked = list(base12[:9])
        else:
            picked = list(base12[:8]) + [base12[ban_idx]]
        return [_adjust_built_actor(a, i, tiles[i], msk_add=-3, arm_scale=0.90) for i, a in enumerate(picked)]
    return build_gladiators_roster(tier, tiles, transfer=transfer)


def _ensure_pale_bannerman(
    p_actors: List[dict],
    tier: str,
    tiles: List[Tuple[int, int]],
) -> List[dict]:
    """Ensure mid/late PaleSovereign companies field a realistic living Bannerman retainer."""
    if tier == "early" or _has_player_banner(p_actors):
        return p_actors
    is_mid = tier == "mid"
    idx = len(p_actors)
    if idx < len(tiles):
        banner_bro = _build_actor(
            idx,
            "P",
            "PaleBannerSgt",
            "player",
            tiles[idx],
            hp=82 if is_mid else 88,
            fat_max=118 if is_mid else 124,
            msk=72 if is_mid else 78,
            rsk=38,
            mdef=14 if is_mid else 18,
            rdef=12,
            brav=94 if is_mid else 104,
            init=108,
            body_cond=130 if is_mid else 155,
            head_cond=115 if is_mid else 135,
            body_stam=-12 if is_mid else -14,
            head_stam=-6 if is_mid else -7,
            main=_w_banner(),
            off=None,
            ammo=None,
            bag=[_w_battle_whip(), _t_net()],
            perks=["perk.rally_the_troops", "perk.fortified_mind", "perk.quick_hands", "perk.nimble", "perk.rotation"],
            nimble_mult=0.48,
        )
        p_actors.append(banner_bro)
    return p_actors


def _build_player_side_g85(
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
        p_actors = _build_gladiators_roster_g85(tier, p_tiles, transfer=use_transfer)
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
            p_actors = _ensure_pale_bannerman(p_actors, tier, p_tiles)
            corpse_pool = (0, 2, 6, 11, 14)[(ti + oi) % 5] if use_scourge else 0
    if tier in ("mid", "late"):
        assert _has_player_banner(p_actors), f"Gen 85 bannerman invariant failed for {origin}/{tier}"
    return p_actors, templates, oath, corpse_pool


def build_train85() -> dict:
    """Build 6-origin balanced Gen 85 training bundle (`snapshots_train_gen85.json`, 216 maps)."""
    out_path = DATA_DIR / "snapshots_train_gen85.json"
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))

    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, TRAIN_SEEDS)
    pale_tmpls = _extract_pale_player_templates(TRAIN_SEEDS)

    snaps: Dict[str, dict] = {}
    used_md5s = set()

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
                sd = 36100 + oi * 100 + seq_idx
                camp_name, theme_pref = camp_list[ti % len(camp_list)]
                salt = 0
                while True:
                    rng = random.Random(
                        int(hashlib.sha256(f"g85:train85:{origin}:{tier}:{camp_name}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
                    )
                    smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                    m_md5 = _map_md5({"map": smap})
                    if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                        used_md5s.add(m_md5)
                        break
                    salt += 1
                p_tiles = _pick_tiles(smap, "P", 18, rng)
                e_tiles = _pick_tiles(smap, "E", 20, rng)
                p_actors, templates, oath, corpse_pool = _build_player_side_g85(origin, tier, p_tiles, pale_tmpls, ti, oi, False)
                e_actors, enemy_family = build_gen84_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                form_name = (
                    f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}_Ban"
                    if origin == "PaleSovereign"
                    else f"{origin}_{tier}_StdBan"
                )
                key = f"g85_train_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": "g85_train",
                    "split": "train85",
                    "origin": origin,
                    "campaign": f"G85_TrainGroup_{origin}_{tier}_{(ti % 2) + 1}",
                    "formation": form_name,
                    "enemy_family": enemy_family,
                    "terrain": tname,
                    "difficulty": tier,
                    "opponent_policy": "EnemyBC_Mixed",
                    "is_mirror": False,
                    "camp": camp_name,
                    "seed": sd,
                    "oath": oath,
                    "corpsePool": corpse_pool,
                    "templates": templates,
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    assert len(snaps) == 216
    assert len(used_md5s & all_prior_md5s) == 0
    bundle = {
        "version": "gen85_cross_origin_train85_v1",
        "split": "train85",
        "sealed_blind": False,
        "bannerman_verified_mid_late": True,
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
        f"Generated Gen 85 [train85] bundle: count={len(snaps)} | fam={bundle['family_counts']} | "
        f"prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def build_dev96_g85() -> dict:
    """Build 96 unseen Bannerman-verified Gen 85 Dev maps (`snapshots_dev_gen85.json`)."""
    out_path = DATA_DIR / "snapshots_dev_gen85.json"
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))

    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, TRAIN_SEEDS)
    pale_tmpls = _extract_pale_player_templates(TRAIN_SEEDS)

    snaps: Dict[str, dict] = {}
    used_md5s = set()
    seq_global = 0

    # 6 origins x 16 = 96 battles: Early 3 / Mid 7 / Late 6 with strong coverage of all 6 families
    for oi, origin in enumerate(ALL_SIX_ORIGINS):
        is_peas = origin == "PeasantMilitia"
        e_camps = ORIGIN_TIER_CAMPS[(origin, "early")]
        m_camps = ORIGIN_TIER_CAMPS[(origin, "mid")]
        l_camps = ORIGIN_TIER_CAMPS[(origin, "late")]
        schedule: List[Tuple[str, str, str]] = [
            # 3 early
            ("early", e_camps[0][0], e_camps[0][1]),
            ("early", e_camps[2 % len(e_camps)][0], e_camps[2 % len(e_camps)][1]),
            ("early", e_camps[4 % len(e_camps)][0], e_camps[4 % len(e_camps)][1]),
            # 7 mid (Orcs x2, Ancient, Necro/Undead, Nomad, Noble, Beasts/Southern)
            ("mid", "Orc_PeasM15" if is_peas else "Orc_M11", "hills"),
            ("mid", "Orc_PeasM15" if is_peas else "Orc_M11", "plains"),
            ("mid", "Ancient_M13", "hills"),
            ("mid", "Undead_M14", "plains"),
            ("mid", "Nomad_M13", "desert"),
            ("mid", "Noble_M12", "plains"),
            ("mid", m_camps[(oi + 3) % len(m_camps)][0], m_camps[(oi + 3) % len(m_camps)][1]),
            # 6 late (Orcs x2, Ancient, Necro, Nomad/Noble, Diverse late)
            ("late", "Orc_PeasL18" if is_peas else "Orc_L15", "hills"),
            ("late", "Orc_PeasL18" if is_peas else "Orc_L15", "plains"),
            ("late", "Ancient_PeasL18" if is_peas else "Ancient_L16", "hills"),
            ("late", "Necro_L17", "plains"),
            ("late", "Nomad_L15" if oi % 2 == 0 else ("Noble_PeasL18" if is_peas else "Noble_L16"), "desert" if oi % 2 == 0 else "plains"),
            ("late", l_camps[(oi + 4) % len(l_camps)][0], l_camps[(oi + 4) % len(l_camps)][1]),
        ]

        for ti, (tier, camp_name, theme_pref) in enumerate(schedule):
            seq_global += 1
            sd = 38100 + seq_global  # 38101..38196
            salt = 0
            while True:
                rng = random.Random(
                    int(hashlib.sha256(f"g85:dev96:{origin}:{tier}:{camp_name}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
                )
                smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                m_md5 = _map_md5({"map": smap})
                if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                    used_md5s.add(m_md5)
                    break
                salt += 1

            p_tiles = _pick_tiles(smap, "P", 18, rng)
            e_tiles = _pick_tiles(smap, "E", 20, rng)
            p_actors, templates, oath, corpse_pool = _build_player_side_g85(origin, tier, p_tiles, pale_tmpls, ti, oi, False)
            e_actors, enemy_family = build_gen84_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
            form_name = (
                f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}_Ban"
                if origin == "PaleSovereign"
                else f"{origin}_{tier}_StdBan"
            )
            key = f"g85_dev_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
            snaps[key] = {
                "key": key,
                "kind": "g85_dev",
                "split": "dev96_gen85",
                "origin": origin,
                "campaign": f"G85_DevGroup_{origin}_{tier}_{(ti % 2) + 1}",
                "formation": form_name,
                "enemy_family": enemy_family,
                "terrain": tname,
                "difficulty": tier,
                "opponent_policy": "EnemyBC_Mixed",
                "is_mirror": False,
                "camp": camp_name,
                "seed": sd,
                "oath": oath,
                "corpsePool": corpse_pool,
                "templates": templates,
                "map": smap,
                "actors": p_actors + e_actors,
            }

    assert len(snaps) == 96
    assert len(used_md5s & all_prior_md5s) == 0
    bundle = {
        "version": "gen85_cross_origin_dev96_v1",
        "split": "dev96_gen85",
        "sealed_blind": False,
        "bannerman_verified_mid_late": True,
        "origins": list(ALL_SIX_ORIGINS),
        "count": len(snaps),
        "checked_prior_files": all_prior_files,
        "unique_map_md5_count": len(used_md5s),
        "prior_overlap_md5_count": 0,
        "family_counts": dict(Counter(s["enemy_family"] for s in snaps.values())),
        "origin_counts": dict(Counter(s["origin"] for s in snaps.values())),
        "snapshots": snaps,
    }
    out_path.write_text(json.dumps(bundle, ensure_ascii=False), encoding="utf-8")
    print(
        f"Generated Gen 85 [dev96] bundle: count={len(snaps)} | fam={bundle['family_counts']} | "
        f"prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def build_blind300_g85() -> dict:
    """STRICT ONE-SHOT Stage 4 Blind 300 (`snapshots_blind_cross_origin_gen85.json`) with realistic Bannerman rosters."""
    out_path = DATA_DIR / "snapshots_blind_cross_origin_gen85.json"
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))

    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, HOLDOUT_SEEDS)
    pale_tmpls = _extract_pale_player_templates(HOLDOUT_SEEDS)

    tier_counts = [("early", 15), ("mid", 20), ("late", 15)]
    seed_base = 49100  # 49101+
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
                        int(hashlib.sha256(f"g85:blind300:{origin}:{tier}:{camp_name}:{sd}:859000:{salt}".encode()).hexdigest()[:8], 16)
                    )
                    smap, tname = _gen_living_b_map(rng, theme_pref, width=28, height=22)
                    m_md5 = _map_md5({"map": smap})
                    if m_md5 not in all_prior_md5s and m_md5 not in used_md5s:
                        used_md5s.add(m_md5)
                        break
                    salt += 1

                p_tiles = _pick_tiles(smap, "P", 18, rng)
                e_tiles = _pick_tiles(smap, "E", 20, rng)
                p_actors, templates, oath, corpse_pool = _build_player_side_g85(origin, tier, p_tiles, pale_tmpls, ti, oi, use_transfer)
                e_actors, enemy_family = build_gen83_enemy_camp(camp_name, e_tiles, len(p_actors), epool)
                form_name = (
                    f"{origin}_{tier}_TransferPhalanx"
                    if use_transfer
                    else (
                        f"{origin}_{tier}_{'Scourge' if oath == 2 else ('Champ' if oath == 1 else 'PreOath')}_Ban"
                        if origin == "PaleSovereign"
                        else f"{origin}_{tier}_StdBan"
                    )
                )
                key = f"g85_blind300_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": "g85_blind300",
                    "split": "blind300_gen85",
                    "origin": origin,
                    "campaign": f"G85_Blind300Group_{origin}_{tier}_{(ti % 2) + 1}",
                    "formation": form_name,
                    "enemy_family": enemy_family,
                    "terrain": tname,
                    "difficulty": tier,
                    "opponent_policy": "EnemyBC_Mixed",
                    "is_mirror": False,
                    "camp": camp_name,
                    "seed": sd,
                    "oath": oath,
                    "corpsePool": corpse_pool,
                    "templates": templates,
                    "map": smap,
                    "actors": p_actors + e_actors,
                }

    assert len(used_md5s & all_prior_md5s) == 0, "FATAL MD5 overlap in blind300_gen85!"
    assert len(snaps) == 300
    bundle = {
        "version": "gen85_cross_origin_blind300_v1",
        "split": "blind300_gen85",
        "sealed_blind": True,
        "bannerman_verified_mid_late": True,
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
        f"Generated Gen 85 [blind300] bundle: count={len(snaps)} | fam={bundle['family_counts']} | "
        f"prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=["train85", "dev96", "blind300"], required=True)
    args = ap.parse_args()
    if args.split == "train85":
        build_train85()
    elif args.split == "dev96":
        build_dev96_g85()
    else:
        build_blind300_g85()


if __name__ == "__main__":
    main()
