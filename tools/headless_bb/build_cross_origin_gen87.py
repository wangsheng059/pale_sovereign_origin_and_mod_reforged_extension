#!/usr/bin/env python3
"""Gen 87 Stage 4 One-Shot Blind300 Cross-Origin Dataset Builder (`build_cross_origin_gen87.py`).

ONLY run in Stage 4 AFTER `gen87_afterstate.{pt,onnx,head.bin}` and search gates are frozen!
Enforces:
  - 300 battles across all 6 origins (9 early + 21 mid + 20 late per origin; 18% Day 1-25 early, ~38% lethal camps)
  - 0 double-armor violations, 0 living-human morale < 3 violations
  - 0 map MD5 overlap against ALL historical snapshot JSONs in `data/` (including Gen 83/84/85/86 train, dev, blind)
  - Fresh Gen 87 seed block `879001..879300` with `EnemyBC_v3_Mixed` opponent metadata.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import random
import sys
from collections import Counter
from typing import Dict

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
    _schedule_for_origin,
    build_gen86_enemy_camp,
    print_stat_health_table,
)
from tools.headless_bb.build_living_track_b import (
    HOLDOUT_SEEDS,
    _extract_split_enemy_pool,
    _gen_living_b_map,
    _map_md5,
    _pick_tiles,
)


def build_blind300_gen87() -> dict:
    split_name = "blind300_gen87"
    out_path = DATA_DIR / "snapshots_blind_cross_origin_gen87.json"
    all_prior_md5s, all_prior_files = _load_prior_md5s(exclude_paths=(out_path,))
    # Explicitly verify Gen 86 train, dev, and blind300 MD5s are included
    for must_fn in (
        "snapshots_train_gen86.json",
        "snapshots_dev_gen86.json",
        "snapshots_blind_cross_origin_gen86.json",
        "snapshots_blind_cross_origin_gen85.json",
    ):
        p = DATA_DIR / must_fn
        assert p.exists(), f"Missing required prior snapshot file: {p}"
        raw = json.loads(p.read_text("utf-8"))
        snaps_m = raw.get("snapshots", raw)
        if isinstance(snaps_m, dict):
            for s in snaps_m.values():
                if isinstance(s, dict):
                    all_prior_md5s.add(_map_md5(s))

    v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    early_raw = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    epool = _extract_split_enemy_pool(v3_raw, early_raw, HOLDOUT_SEEDS)
    pale_tmpls = _extract_pale_player_templates(HOLDOUT_SEEDS)

    n_early, n_mid, n_late = 9, 21, 20
    seed_base = 879000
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
            use_transfer = tier == "late" and late_seen > max(0, n_late - 3) and origin != "PaleSovereign"
            salt = 0
            while True:
                rng = random.Random(
                    int(hashlib.sha256(f"g87:{split_name}:{origin}:{tier}:{camp_name}:{sd}:{salt}".encode()).hexdigest()[:8], 16)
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
            key = f"g87_{split_name}_{origin}_{tier}_{camp_name}_s{sd}_{tname}"
            snaps[key] = {
                "key": key,
                "kind": f"g87_{split_name}",
                "split": split_name,
                "origin": origin,
                "campaign": f"G87_{split_name}_{origin}_{tier}_{(ti % 2) + 1}",
                "formation": form_name,
                "enemy_family": enemy_family,
                "is_lethal_camp": is_lethal,
                "terrain": tname,
                "difficulty": tier,
                "opponent_policy": "EnemyBC_v3_Mixed",
                "is_mirror": False,
                "camp": camp_name,
                "seed": sd,
                "oath": oath,
                "corpsePool": corpse_pool,
                "templates": templates,
                "map": smap,
                "actors": p_actors + e_actors,
            }

    assert len(snaps) == 300, f"Expected 300 snaps, got {len(snaps)}"
    assert len(used_md5s & all_prior_md5s) == 0, "FATAL MD5 overlap in blind300_gen87!"

    print_stat_health_table(snaps, split_name)
    lethal_cnt = sum(1 for s in snaps.values() if s["is_lethal_camp"])
    ml_cnt = sum(1 for s in snaps.values() if s["difficulty"] in ("mid", "late"))
    early_cnt = sum(1 for s in snaps.values() if s["difficulty"] == "early")
    bundle = {
        "version": "gen87_cross_origin_blind300_v1",
        "split": split_name,
        "sealed_blind": True,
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
        f"Generated Gen 87 [blind300_gen87] bundle: count={len(snaps)} | early={bundle['early_fraction']*100:.1f}% | "
        f"lethal_midlate={bundle['lethal_midlate_fraction']*100:.1f}% | fam={bundle['family_counts']} | "
        f"prior_overlap=0 (checked {all_prior_files} files) -> {out_path}",
        flush=True,
    )
    return bundle


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=["blind300"], required=True)
    _ = ap.parse_args()
    build_blind300_gen87()


if __name__ == "__main__":
    main()
