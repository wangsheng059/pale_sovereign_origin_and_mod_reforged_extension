#!/usr/bin/env python3
"""Gen 88 Stage 2.5 & Stage 3 Sampling Driver (`gen88_sampler.py`).

Strict Single-GPU-Process Isolation: NEVER imports PyTorch!
Key Gen 88 upgrades over Gen 87:
  1. Uniform `expected_afterstate=true` across ALL prior afterstate generation (`val_crn64_gen88.zbin`
     & `EI-1..EI-4` `.zbin v5` shards), while 64-CRN terminal rollouts stay 100% stochastic!
  2. Exact 3-source training mix:
       - 65% 10-family PvE from `snapshots_train_gen88.json` (`75% enemy_bc_v4 + 25% aggro`)
       - 25% 6-origin Early/Mid/Late horizontal mirror symmetric Plan-B self-play (`128..192 sims`)
       - 10% sanitized live mid/endgame telemetry (`R3–R12`, strict zero MD5 overlap vs ALL dev/blind sets)
  3. Dynamic `2.0x` oversampling on weak families/origins and Early/Mid mirror losses.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import pathlib
import sys
import time
import zlib
from collections import defaultdict
from typing import Dict, List, Optional, Set, Tuple

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
HBB_DIR = pathlib.Path(__file__).resolve().parents[1]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))
if str(HBB_DIR) not in sys.path:
    sys.path.insert(0, str(HBB_DIR))

from tools.headless_bb.ml.gen87_sampler import (
    DATA_DIR,
    _audit_single_armor_snap,
    _compress_and_write,
    _find_ort_dll,
    _load_models,
    _load_protected_md5s_g87,
    _unpack_quick_stats,
)


def _parse_csv_paths(csv_str: str) -> List[pathlib.Path]:
    return [pathlib.Path(x.strip()) for x in str(csv_str or "").split(",") if x.strip()]


def _iter_bundle_snapshots(raw: object) -> List[dict]:
    """Extract snapshot or live-record dicts from standard bundle JSON layouts."""
    out: List[dict] = []
    if isinstance(raw, dict):
        if "snapshots" in raw:
            snaps = raw["snapshots"]
            if isinstance(snaps, dict):
                for _k, s in sorted(snaps.items()):
                    if isinstance(s, dict):
                        out.append(s)
            elif isinstance(snaps, list):
                for s in snaps:
                    if isinstance(s, dict):
                        out.append(s)
        elif "records" in raw and isinstance(raw["records"], list):
            for rec in raw["records"]:
                if isinstance(rec, dict):
                    live = rec.get("live", rec)
                    if isinstance(live, dict):
                        out.append(live)
        else:
            for _k, s in sorted(raw.items()):
                if isinstance(s, dict):
                    out.append(s)
    elif isinstance(raw, list):
        for rec in raw:
            if isinstance(rec, dict):
                live = rec.get("live", rec)
                if isinstance(live, dict):
                    out.append(live)
    return out


def _load_protected_md5s_g88(
    extra_protected_bundles: Optional[List[pathlib.Path]] = None,
) -> Set[str]:
    from tools.headless_bb.ml.train_gen87 import _map_md5_from_snap_or_live

    md5s = _load_protected_md5s_g87()
    for fn in (
        "snapshots_dev_gen88.json",
        "snapshots_blind_fast60_gen88.json",
        "snapshots_mirror12_gen88.json",
        "snapshots_hard60_gen885.json",
        "snapshots_hard_serial24_gen885.json",
        "snapshots_hard_blind36_gen885.json",
        "snapshots_mirror_arena36_gen885.json",
        "snapshots_blind5fam60_gen90.json",
        "snapshots_val_gen89.json",
        "snapshots_val_gen90.json",
    ):
        p = DATA_DIR / fn
        if p.exists():
            raw = json.loads(p.read_text("utf-8"))
            for s in _iter_bundle_snapshots(raw):
                md5s.add(_map_md5_from_snap_or_live(s))
    for ep in extra_protected_bundles or []:
        assert ep.exists(), f"Missing --extra-protected-bundle: {ep}"
        raw = json.loads(ep.read_text("utf-8"))
        for s in _iter_bundle_snapshots(raw):
            md5s.add(_map_md5_from_snap_or_live(s))
    return md5s


def _select_with_extra_pool(
    base_pool: List[str],
    extra_pool: List[str],
    n_target: int,
    rng: np.random.Generator,
) -> List[str]:
    """Draw `n_target` items while ensuring supplied extra pools are well represented without starvation."""
    if n_target <= 0:
        return []
    if not extra_pool:
        idx = rng.permutation(len(base_pool))
        return [base_pool[int(idx[i % len(base_pool)])] for i in range(n_target)]
    if not base_pool:
        idx = rng.permutation(len(extra_pool))
        return [extra_pool[int(idx[i % len(extra_pool)])] for i in range(n_target)]
    n_ext = min(len(extra_pool), max(1, n_target // 2))
    n_base = n_target - n_ext
    ext_idx = rng.permutation(len(extra_pool))
    base_idx = rng.permutation(len(base_pool))
    sel = [extra_pool[int(ext_idx[i % len(extra_pool)])] for i in range(n_ext)]
    sel.extend(base_pool[int(base_idx[i % len(base_pool)])] for i in range(n_base))
    order = rng.permutation(len(sel))
    return [sel[int(i)] for i in order]


def load_gen88_train_pool(
    oversample_cfg_path: Optional[pathlib.Path] = None,
    telemetry_clean_json: Optional[pathlib.Path] = None,
    hard_pool_json: Optional[pathlib.Path] = None,
    mix_profile: str = "default",
    extra_protected_bundles: Optional[List[pathlib.Path]] = None,
    extra_mirror_pools: Optional[List[pathlib.Path]] = None,
    extra_formation_pools: Optional[List[pathlib.Path]] = None,
) -> Tuple[List[str], Dict[str, object]]:
    """Build training pool:
    - `default`: Gen 88 3-source mix (65/25/10) or Gen 88.5 4-source mix when `hard_pool_json` is provided
      (45% hard 13-drift PvE + 30% 6-origin sym mirror + 15% gen88 PvE + 10% clean R3-R12 telemetry).
    - `g89_balanced`: Gen 89 1000-slot interleaved 20-slot mix
      (45% M contested mirror + 35% G+T standard/updated formations & R3-R12 telemetry + 20% H hard PvE camps).
    """
    from tools.headless_bb.ml.train_gen87 import _map_md5_from_snap_or_live

    assert mix_profile in ("default", "g89_balanced", "g90_anchored"), f"Unsupported mix_profile: {mix_profile}"
    ext_prot = list(extra_protected_bundles or [])
    if mix_profile in ("g89_balanced", "g90_anchored"):
        # Auto-protect Gen 89 & Gen 90 validation bundles if present in DATA_DIR to prevent accidental MD5 leakage
        for val_fn in ("snapshots_val_gen89.json", "snapshots_val_gen90.json"):
            val_def = DATA_DIR / val_fn
            if val_def.exists():
                ext_resolved = {p.resolve() for p in ext_prot if p.exists()}
                if val_def.resolve() not in ext_resolved:
                    ext_prot.append(val_def)
        if hard_pool_json is None:
            default_hp = DATA_DIR / "snapshots_hard_train_gen885.json"
            if default_hp.exists():
                hard_pool_json = default_hp

    protected = _load_protected_md5s_g88(extra_protected_bundles=ext_prot)
    g88_tr_path = DATA_DIR / "snapshots_train_gen88.json"
    assert g88_tr_path.exists(), f"Missing {g88_tr_path}"
    raw_g88 = json.loads(g88_tr_path.read_text("utf-8")).get("snapshots", {})

    pve_entries: List[Tuple[str, str, str, str, bool]] = []
    mirror_entries: List[Tuple[str, str, str, str, bool]] = []
    md5_by_str: Dict[str, str] = {}
    tot_da_v = 0
    tot_mor_v = 0

    for _k, s in sorted(raw_g88.items()):
        md5_s = _map_md5_from_snap_or_live(s)
        if md5_s in protected:
            continue
        da_v, mor_v = _audit_single_armor_snap(s)
        tot_da_v += da_v
        tot_mor_v += mor_v
        sc = dict(s)
        sc["g82Living"] = True
        sc["useUPve"] = False
        is_mir = bool(s.get("is_mirror", False) or s.get("enemy_family") == "Mirror")
        sc["is_mirror"] = is_mir
        s_str = json.dumps(sc, separators=(",", ":"))
        md5_by_str[s_str] = md5_s
        rec_t = (
            s_str,
            str(s.get("origin", "")),
            str(s.get("enemy_family", "")),
            str(s.get("difficulty", "")),
            bool(s.get("is_lethal_camp", False)),
        )
        if is_mir:
            mirror_entries.append(rec_t)
        else:
            pve_entries.append(rec_t)

    assert tot_da_v == 0, f"FATAL: Found {tot_da_v} double-armor violations in snapshots_train_gen88.json!"
    assert tot_mor_v == 0, f"FATAL: Found {tot_mor_v} human morale<3 violations in snapshots_train_gen88.json!"

    # Apply dynamic 2.0x oversampling on weak (origin, enemy_family) & Early/Mid mirror losses
    hot_origins: Set[str] = set()
    hot_fams: Set[str] = set()
    pair_weights: Dict[Tuple[str, str], int] = {}
    mirror_early_mid_boost = False
    if oversample_cfg_path and oversample_cfg_path.exists():
        cfg = json.loads(oversample_cfg_path.read_text("utf-8"))
        hot_origins = set(cfg.get("hot_origins", []))
        hot_fams = set(cfg.get("hot_families", []))
        mirror_early_mid_boost = bool(cfg.get("mirror_early_mid_boost", False))
        for item in cfg.get("pair_weights", []):
            if isinstance(item, dict) and "origin" in item and "enemy_family" in item:
                pair_weights[(str(item["origin"]), str(item["enemy_family"]))] = max(0, int(item.get("extra_copies", 1)))

    pve_pool: List[str] = []
    for s_str, ori, fam, _diff, _is_l in pve_entries:
        pve_pool.append(s_str)
        ex = pair_weights.get((ori, fam), 0)
        if ex == 0 and (ori in hot_origins or fam in hot_fams):
            ex = 1
        # Exact 2.0x max oversampling per Gen 88 spec
        if ex > 0:
            pve_pool.append(s_str)

    # Also include real train-seed mirror snapshots from snapshots_multi_v3.json
    tr_seeds = ("_s606", "_s707", "_s808", "_s909", "_s1010")
    mv3_p = DATA_DIR / "snapshots_multi_v3.json"
    real_mirrors: List[str] = []
    if mv3_p.exists():
        raw_m3 = json.loads(mv3_p.read_text("utf-8")).get("snapshots", {})
        for k, s in sorted(raw_m3.items()):
            if not k.startswith("mirror_") or not any(tok in k for tok in tr_seeds):
                continue
            md5_s = _map_md5_from_snap_or_live(s)
            if md5_s in protected:
                continue
            sc = dict(s)
            sc["g82Living"] = True
            sc["is_mirror"] = True
            sc["useUPve"] = False
            s_str = json.dumps(sc, separators=(",", ":"))
            md5_by_str[s_str] = md5_s
            real_mirrors.append(s_str)

    mirror_base: List[str] = []
    for s_str, ori, _fam, diff, _is_l in mirror_entries:
        mirror_base.append(s_str)
        if diff in ("early", "mid") and (mirror_early_mid_boost or ori in hot_origins):
            mirror_base.append(s_str)
    mirror_base.extend(real_mirrors)

    # Sanitized live mid/endgame telemetry slices (`R3-R12`, zero blind overlap)
    telem_base: List[str] = []
    t_path = telemetry_clean_json or (DATA_DIR / "live_telemetry_clean.json")
    if t_path and t_path.exists():
        traw = json.loads(t_path.read_text("utf-8"))
        t_recs = traw.get("records", []) if isinstance(traw, dict) else []
        seen_mr = set()
        for rec in t_recs:
            rnd = int(rec.get("round", 0) or 0)
            if rnd < 3 or rnd > 12:
                continue
            live = rec.get("live")
            if not isinstance(live, dict) or not isinstance(live.get("actors"), list):
                continue
            md5_r = _map_md5_from_snap_or_live(live)
            if md5_r in protected:
                continue
            mr = (md5_r, rnd)
            if mr in seen_mr:
                continue
            seen_mr.add(mr)
            lc = dict(live)
            lc["g82Living"] = True
            lc["isMirror"] = False
            lc["useUPve"] = False
            s_str = json.dumps(lc, separators=(",", ":"))
            md5_by_str[s_str] = md5_r
            telem_base.append(s_str)

    # Optional Gen 88.5 Hard 13-drift training pool
    hard_pve_pool: List[str] = []
    hard_pve_meta: List[Tuple[str, str, str, str]] = []
    hard_mirror_entries: List[str] = []
    if hard_pool_json and hard_pool_json.exists():
        raw_hp = json.loads(hard_pool_json.read_text("utf-8")).get("snapshots", {})
        for _k, s in sorted(raw_hp.items()):
            md5_s = _map_md5_from_snap_or_live(s)
            if md5_s in protected:
                continue
            da_v, mor_v = _audit_single_armor_snap(s)
            tot_da_v += da_v
            tot_mor_v += mor_v
            sc = dict(s)
            sc["g82Living"] = True
            sc["useUPve"] = False
            is_mir = bool(s.get("is_mirror", False) or s.get("enemy_family") == "Mirror")
            sc["is_mirror"] = is_mir
            s_str = json.dumps(sc, separators=(",", ":"))
            md5_by_str[s_str] = md5_s
            if is_mir:
                hard_mirror_entries.append(s_str)
            else:
                ori = str(s.get("origin", ""))
                fam = str(s.get("enemy_family", ""))
                diff = str(s.get("difficulty", ""))
                hard_pve_pool.append(s_str)
                hard_pve_meta.append((s_str, ori, fam, diff))
                ex = pair_weights.get((ori, fam), 0)
                if ex == 0 and (ori in hot_origins or fam in hot_fams):
                    ex = 1
                if ex > 0:
                    hard_pve_pool.append(s_str)
        assert tot_da_v == 0, f"FATAL: Found {tot_da_v} double-armor violations in {hard_pool_json}!"
        assert tot_mor_v == 0, f"FATAL: Found {tot_mor_v} human morale<3 violations in {hard_pool_json}!"

    # Optional Gen 89 extra mirror and updated-formation snapshot pools
    extra_mirror_entries: List[str] = []
    for mp in extra_mirror_pools or []:
        assert mp.exists(), f"Missing --extra-mirror-pool: {mp}"
        raw_em = json.loads(mp.read_text("utf-8"))
        for s in _iter_bundle_snapshots(raw_em):
            md5_s = _map_md5_from_snap_or_live(s)
            if md5_s in protected:
                continue
            da_v, mor_v = _audit_single_armor_snap(s)
            tot_da_v += da_v
            tot_mor_v += mor_v
            sc = dict(s)
            sc["g82Living"] = True
            sc["useUPve"] = False
            sc["is_mirror"] = True
            s_str = json.dumps(sc, separators=(",", ":"))
            md5_by_str[s_str] = md5_s
            extra_mirror_entries.append(s_str)
        assert tot_da_v == 0, f"FATAL: Found {tot_da_v} double-armor violations in {mp}!"
        assert tot_mor_v == 0, f"FATAL: Found {tot_mor_v} human morale<3 violations in {mp}!"

    extra_formation_entries: List[str] = []
    extra_formation_meta: List[Tuple[str, str, str, str]] = []
    for fp in extra_formation_pools or []:
        assert fp.exists(), f"Missing --extra-formation-pool: {fp}"
        raw_ef = json.loads(fp.read_text("utf-8"))
        for s in _iter_bundle_snapshots(raw_ef):
            md5_s = _map_md5_from_snap_or_live(s)
            if md5_s in protected:
                continue
            da_v, mor_v = _audit_single_armor_snap(s)
            tot_da_v += da_v
            tot_mor_v += mor_v
            sc = dict(s)
            sc["g82Living"] = True
            sc["useUPve"] = False
            is_mir = bool(s.get("is_mirror", False) or s.get("enemy_family") == "Mirror")
            sc["is_mirror"] = is_mir
            s_str = json.dumps(sc, separators=(",", ":"))
            md5_by_str[s_str] = md5_s
            extra_formation_entries.append(s_str)
            ori = str(s.get("origin", ""))
            fam = str(s.get("enemy_family", ""))
            diff = str(s.get("difficulty", ""))
            if not is_mir:
                extra_formation_meta.append((s_str, ori, fam, diff))
            ex = pair_weights.get((ori, fam), 0)
            if ex == 0 and (ori in hot_origins or fam in hot_fams):
                ex = 1
            if ex > 0:
                extra_formation_entries.append(s_str)
        assert tot_da_v == 0, f"FATAL: Found {tot_da_v} double-armor violations in {fp}!"
        assert tot_mor_v == 0, f"FATAL: Found {tot_mor_v} human morale<3 violations in {fp}!"

    if mix_profile == "g90_anchored":
        # Gen 90 exact 1000-slot anchored mix (20-slot interleaved: 8 M / 7 B / 5 L):
        #   40% (400 = 8/20) M: Contested Mirror & Close Tug-of-War
        #   35% (350 = 7/20) B: 11-Family Balanced PvE (family round-robin + up to 70 R3-R12 telemetry)
        #   25% (250 = 5/20) L: Late heavy-armor / Gladiators / Crusaders / Ancient endurance battles
        mirror_core = list(hard_mirror_entries) + list(mirror_base)
        assert mirror_core or extra_mirror_entries, "g90_anchored requires non-empty mirror pool"

        by_fam_pve: Dict[str, List[str]] = defaultdict(list)
        late_prio: List[str] = []
        late_other: List[str] = []
        prio_fams = {"DraugrCrusaders", "Undead", "Nobles", "SouthernNomads", "Southern", "Orcs"}
        prio_oris = {"Gladiators", "LoneWolf", "Mercenaries", "PaleSovereign"}

        def _add_pve_meta(s_str: str, ori: str, fam: str, diff: str) -> None:
            fkey = fam if fam else "Unknown"
            by_fam_pve[fkey].append(s_str)
            if diff == "late":
                if fam in prio_fams or ori in prio_oris:
                    late_prio.append(s_str)
                else:
                    late_other.append(s_str)

        for s_str, ori, fam, diff, _is_l in pve_entries:
            _add_pve_meta(s_str, ori, fam, diff)
        for s_str, ori, fam, diff in hard_pve_meta:
            _add_pve_meta(s_str, ori, fam, diff)
        for s_str, ori, fam, diff in extra_formation_meta:
            _add_pve_meta(s_str, ori, fam, diff)

        assert by_fam_pve, "g90_anchored requires non-empty PvE pool"
        late_all = list(late_prio) + list(late_other)
        assert late_all, "g90_anchored requires non-empty late endurance pool"

        rng = np.random.default_rng(90301)
        n_mir_t = 400
        n_late_t = 250
        n_tel_t = min(70, len(telem_base)) if telem_base else 0
        n_bal_pve_t = 350 - n_tel_t

        mr_sel = _select_with_extra_pool(mirror_core, extra_mirror_entries, n_mir_t, rng)

        # Round-robin family-balanced PvE draw across all available enemy families
        fam_names = sorted(by_fam_pve.keys())
        fam_shuf: Dict[str, List[str]] = {}
        fam_pos: Dict[str, int] = {}
        for fn in fam_names:
            arr = by_fam_pve[fn]
            idx_f = rng.permutation(len(arr))
            fam_shuf[fn] = [arr[int(i)] for i in idx_f]
            fam_pos[fn] = 0
        bal_sel: List[str] = []
        fi_rr = 0
        while len(bal_sel) < n_bal_pve_t:
            fn = fam_names[fi_rr % len(fam_names)]
            fi_rr += 1
            arr = fam_shuf[fn]
            pos_f = fam_pos[fn]
            bal_sel.append(arr[pos_f % len(arr)])
            fam_pos[fn] = pos_f + 1
        if n_tel_t > 0:
            tl_idx = rng.permutation(len(telem_base))
            bal_sel.extend(telem_base[int(tl_idx[i % len(telem_base)])] for i in range(n_tel_t))
        bal_order = rng.permutation(len(bal_sel))
        bal_sel = [bal_sel[int(i)] for i in bal_order]

        # Late endurance selection: prioritize heavy-armor/Crusader/Ancient/Gladiator camps
        late_sel = _select_with_extra_pool(late_other if late_other else late_prio, late_prio, n_late_t, rng)

        # Exact 20-slot interleaved pattern: 8 M (40%), 7 B (35%), 5 L (25%)
        pat20 = ("M", "B", "L", "M", "B", "M", "L", "B", "M", "B", "L", "M", "B", "M", "L", "B", "M", "B", "L", "M")
        pool: List[str] = []
        mi = bi = li = 0
        for k in range(n_mir_t + len(bal_sel) + n_late_t):
            code = pat20[k % 20]
            if code == "M" and mi < len(mr_sel):
                pool.append(mr_sel[mi]); mi += 1
            elif code == "B" and bi < len(bal_sel):
                pool.append(bal_sel[bi]); bi += 1
            elif code == "L" and li < len(late_sel):
                pool.append(late_sel[li]); li += 1
            elif bi < len(bal_sel):
                pool.append(bal_sel[bi]); bi += 1
            elif mi < len(mr_sel):
                pool.append(mr_sel[mi]); mi += 1
            elif li < len(late_sel):
                pool.append(late_sel[li]); li += 1

        protected_overlap = sum(1 for s_str in pool if md5_by_str.get(s_str, "") in protected)
        assert protected_overlap == 0, f"FATAL: Found {protected_overlap} protected MD5 overlaps in g90_anchored pool!"

        stats = {
            "mode": "g90_anchored",
            "protected_md5s": len(protected),
            "protected_md5_overlap": protected_overlap,
            "n_pve_families": len(fam_names),
            "pve_families": fam_names,
            "mirror_total_pool": len(mirror_core) + len(extra_mirror_entries),
            "late_prio_pool": len(late_prio),
            "late_total_pool": len(late_all),
            "telemetry_r3_r12_clean": len(telem_base),
            "pool_mirror": mi,
            "pool_balanced_pve": bi,
            "pool_late_endurance": li,
            "total_pool": len(pool),
            "mirror_pct": round(100.0 * mi / max(1, len(pool)), 1),
            "balanced_pve_pct": round(100.0 * bi / max(1, len(pool)), 1),
            "late_endurance_pct": round(100.0 * li / max(1, len(pool)), 1),
            "double_armor_violations": tot_da_v,
            "human_morale_lt3": tot_mor_v,
        }
        return pool, stats

    if mix_profile == "g89_balanced":
        # Gen 89 exact 1000-slot balanced mix:
        #   45% (450 = 9/20) M: Contested Mirror & Close Tug-of-War
        #   35% (350 = 7/20) G+T: Standard Dev + Updated Formations (25% G = 5/20) + Clean R3-R12 Telemetry (10% T = 2/20)
        #   20% (200 = 4/20) H: High-Difficulty PvE Camps (excluding SymMirrorTrain which go to M)
        mirror_core = list(hard_mirror_entries) + list(mirror_base)
        assert mirror_core or extra_mirror_entries, "g89_balanced requires non-empty mirror pool"
        assert pve_pool or extra_formation_entries, "g89_balanced requires non-empty standard/formation PvE pool"
        assert hard_pve_pool, "g89_balanced requires non-empty hard PvE pool (--hard-pool or snapshots_hard_train_gen885.json)"

        n_mir_t = 450
        n_hpve_t = 200
        n_tel_t = 100 if telem_base else 0
        n_gpve_t = 350 - n_tel_t  # 250 when telemetry present, else 350 so G+T == 350 (35.0%) always

        rng = np.random.default_rng(89301)
        mr_sel = _select_with_extra_pool(mirror_core, extra_mirror_entries, n_mir_t, rng)
        gp_sel = _select_with_extra_pool(pve_pool, extra_formation_entries, n_gpve_t, rng)
        hp_idx = rng.permutation(len(hard_pve_pool))
        hp_sel = [hard_pve_pool[int(hp_idx[i % len(hard_pve_pool)])] for i in range(n_hpve_t)]
        tl_idx = rng.permutation(len(telem_base)) if telem_base else np.array([], dtype=np.int64)
        tl_sel = [telem_base[int(tl_idx[i % len(telem_base)])] for i in range(n_tel_t)] if n_tel_t > 0 else []

        # Exact 20-slot interleaved pattern: 9 M (45%), 5 G (25%), 2 T (10%), 4 H (20%)
        pat20 = ("M", "G", "M", "H", "M", "G", "M", "T", "H", "M", "G", "M", "H", "M", "G", "M", "T", "G", "M", "H")
        pool: List[str] = []
        mi = gi = ti = hi = 0
        for k in range(n_mir_t + n_gpve_t + n_tel_t + n_hpve_t):
            code = pat20[k % 20]
            if code == "M" and mi < len(mr_sel):
                pool.append(mr_sel[mi]); mi += 1
            elif code == "G" and gi < len(gp_sel):
                pool.append(gp_sel[gi]); gi += 1
            elif code == "T" and ti < len(tl_sel):
                pool.append(tl_sel[ti]); ti += 1
            elif code == "H" and hi < len(hp_sel):
                pool.append(hp_sel[hi]); hi += 1
            elif gi < len(gp_sel):
                pool.append(gp_sel[gi]); gi += 1
            elif mi < len(mr_sel):
                pool.append(mr_sel[mi]); mi += 1
            elif hi < len(hp_sel):
                pool.append(hp_sel[hi]); hi += 1
            elif ti < len(tl_sel):
                pool.append(tl_sel[ti]); ti += 1

        protected_overlap = sum(1 for s_str in pool if md5_by_str.get(s_str, "") in protected)
        assert protected_overlap == 0, f"FATAL: Found {protected_overlap} protected MD5 overlaps in g89_balanced pool!"

        stats = {
            "mode": "g89_balanced",
            "protected_md5s": len(protected),
            "protected_md5_overlap": protected_overlap,
            "hard_pve_with_oversample": len(hard_pve_pool),
            "gen88_pve_with_oversample": len(pve_pool),
            "extra_formation_pool": len(extra_formation_entries),
            "extra_mirror_pool": len(extra_mirror_entries),
            "mirror_total_pool": len(mirror_core) + len(extra_mirror_entries),
            "telemetry_r3_r12_clean": len(telem_base),
            "pool_mirror": mi,
            "pool_gen88_pve": gi,
            "pool_telemetry": ti,
            "pool_g_plus_t": gi + ti,
            "pool_hard_pve": hi,
            "total_pool": len(pool),
            "mirror_pct": round(100.0 * mi / max(1, len(pool)), 1),
            "gen88_pve_pct": round(100.0 * gi / max(1, len(pool)), 1),
            "telem_pct": round(100.0 * ti / max(1, len(pool)), 1),
            "g_plus_t_pct": round(100.0 * (gi + ti) / max(1, len(pool)), 1),
            "hard_pve_pct": round(100.0 * hi / max(1, len(pool)), 1),
            "double_armor_violations": tot_da_v,
            "human_morale_lt3": tot_mor_v,
        }
        return pool, stats

    if hard_pve_pool:
        # Gen 88.5 exact 4-source mix: 45% Hard PvE + 30% Sym Mirror + 15% Gen88 PvE + 10% Telemetry
        mirror_all = list(hard_mirror_entries) + list(mirror_base) + list(extra_mirror_entries)
        pve_all = list(pve_pool) + list(extra_formation_entries)
        n_hpve_t = 450
        n_mir_t = 300
        n_gpve_t = 150
        n_tel_t = 100 if telem_base else 0
        if n_tel_t == 0:
            n_hpve_t = 500
            n_gpve_t = 200
        rng = np.random.default_rng(885301)
        hp_idx = rng.permutation(len(hard_pve_pool))
        gp_idx = rng.permutation(len(pve_all))
        mr_idx = rng.permutation(len(mirror_all))
        tl_idx = rng.permutation(len(telem_base)) if telem_base else np.array([], dtype=np.int64)
        hp_sel = [hard_pve_pool[int(hp_idx[i % len(hard_pve_pool)])] for i in range(n_hpve_t)]
        gp_sel = [pve_all[int(gp_idx[i % len(pve_all)])] for i in range(n_gpve_t)]
        mr_sel = [mirror_all[int(mr_idx[i % len(mirror_all)])] for i in range(n_mir_t)]
        tl_sel = [telem_base[int(tl_idx[i % len(telem_base)])] for i in range(n_tel_t)] if n_tel_t > 0 else []
        # Exact 20-slot interleaved pattern: 9 HardPvE (45%), 6 Mirror (30%), 3 Gen88PvE (15%), 2 Telemetry (10%)
        pat20 = ("H", "M", "H", "G", "H", "M", "H", "M", "T", "H", "M", "G", "H", "M", "H", "H", "M", "G", "T", "H")
        pool: List[str] = []
        hi = gi = mi = ti = 0
        for k in range(n_hpve_t + n_mir_t + n_gpve_t + n_tel_t):
            code = pat20[k % 20]
            if code == "H" and hi < len(hp_sel):
                pool.append(hp_sel[hi]); hi += 1
            elif code == "M" and mi < len(mr_sel):
                pool.append(mr_sel[mi]); mi += 1
            elif code == "G" and gi < len(gp_sel):
                pool.append(gp_sel[gi]); gi += 1
            elif code == "T" and ti < len(tl_sel):
                pool.append(tl_sel[ti]); ti += 1
            elif hi < len(hp_sel):
                pool.append(hp_sel[hi]); hi += 1
            elif mi < len(mr_sel):
                pool.append(mr_sel[mi]); mi += 1
            elif gi < len(gp_sel):
                pool.append(gp_sel[gi]); gi += 1
            elif ti < len(tl_sel):
                pool.append(tl_sel[ti]); ti += 1
        protected_overlap = sum(1 for s_str in pool if md5_by_str.get(s_str, "") in protected)
        assert protected_overlap == 0, f"FATAL: Found {protected_overlap} protected MD5 overlaps in gen885_4source pool!"
        stats = {
            "mode": "gen885_4source",
            "protected_md5s": len(protected),
            "protected_md5_overlap": protected_overlap,
            "hard_pve_with_oversample": len(hard_pve_pool),
            "gen88_pve_with_oversample": len(pve_all),
            "mirror_total_pool": len(mirror_all),
            "telemetry_r3_r12_clean": len(telem_base),
            "pool_hard_pve": hi,
            "pool_mirror": mi,
            "pool_gen88_pve": gi,
            "pool_telemetry": ti,
            "total_pool": len(pool),
            "hard_pve_pct": round(100.0 * hi / max(1, len(pool)), 1),
            "mirror_pct": round(100.0 * mi / max(1, len(pool)), 1),
            "gen88_pve_pct": round(100.0 * gi / max(1, len(pool)), 1),
            "telem_pct": round(100.0 * ti / max(1, len(pool)), 1),
            "double_armor_violations": tot_da_v,
            "human_morale_lt3": tot_mor_v,
        }
        return pool, stats

    # Construct exact 65% PvE / 25% Mirror / 10% Telemetry interleaved pool (total = 1000 slots so every shard keeps exact ratio!)
    pve_all = list(pve_pool) + list(extra_formation_entries)
    mirror_all = list(mirror_base) + list(extra_mirror_entries)
    n_pve_target = 650
    n_mir_target = 250
    n_tel_target = 100 if telem_base else 0
    if n_tel_target == 0:
        n_pve_target = 750

    rng = np.random.default_rng(88301)
    pve_idx = rng.permutation(len(pve_all))
    mir_idx = rng.permutation(len(mirror_all))
    tel_idx = rng.permutation(len(telem_base)) if telem_base else np.array([], dtype=np.int64)

    pve_sel = [pve_all[int(pve_idx[i % len(pve_all)])] for i in range(n_pve_target)]
    mir_sel = [mirror_all[int(mir_idx[i % len(mirror_all)])] for i in range(n_mir_target)]
    tel_sel = [telem_base[int(tel_idx[i % len(telem_base)])] for i in range(n_tel_target)] if n_tel_target > 0 else []

    # Interleave 65/25/10 across the pool so any contiguous slice `[off : off + n_snap_use]` preserves exact 65/25/10 ratio!
    pool: List[str] = []
    pi = mi = ti = 0
    for k in range(n_pve_target + n_mir_target + n_tel_target):
        slot20 = k % 20
        if slot20 in (3, 7, 11, 15, 19) and mi < len(mir_sel):
            pool.append(mir_sel[mi]); mi += 1
        elif slot20 in (9, 18) and ti < len(tel_sel):
            pool.append(tel_sel[ti]); ti += 1
        elif pi < len(pve_sel):
            pool.append(pve_sel[pi]); pi += 1
        elif mi < len(mir_sel):
            pool.append(mir_sel[mi]); mi += 1
        elif ti < len(tel_sel):
            pool.append(tel_sel[ti]); ti += 1

    protected_overlap = sum(1 for s_str in pool if md5_by_str.get(s_str, "") in protected)
    assert protected_overlap == 0, f"FATAL: Found {protected_overlap} protected MD5 overlaps in default pool!"
    stats = {
        "protected_md5s": len(protected),
        "protected_md5_overlap": protected_overlap,
        "pve_unique": len(pve_entries),
        "pve_with_oversample": len(pve_all),
        "mirror_unique": len(mirror_entries) + len(real_mirrors) + len(extra_mirror_entries),
        "telemetry_r3_r12_clean": len(telem_base),
        "pool_pve": pi,
        "pool_mirror": mi,
        "pool_telemetry": ti,
        "total_pool": len(pool),
        "pve_pct": round(100.0 * pi / max(1, len(pool)), 1),
        "mirror_pct": round(100.0 * mi / max(1, len(pool)), 1),
        "telem_pct": round(100.0 * ti / max(1, len(pool)), 1),
        "double_armor_violations": tot_da_v,
        "human_morale_lt3": tot_mor_v,
    }
    return pool, stats


def make_curriculum_g88(dev_eval_json: pathlib.Path, out_cfg_json: pathlib.Path) -> dict:
    """Compute weak family/origin & Early/Mid mirror 2.0x oversampling config from `dev120_gen88` eval JSON."""
    d = json.loads(dev_eval_json.read_text("utf-8"))
    recs = d.get("records", [])
    assert recs, f"No records in {dev_eval_json}"

    by_pair: Dict[Tuple[str, str], List[dict]] = defaultdict(list)
    by_ori: Dict[str, List[dict]] = defaultdict(list)
    by_fam: Dict[str, List[dict]] = defaultdict(list)
    mirror_em_losses = 0
    mirror_em_n = 0
    for r in recs:
        ori = str(r.get("origin", ""))
        fam = str(r.get("enemy_family", ""))
        diff = str(r.get("difficulty", ""))
        by_pair[(ori, fam)].append(r)
        by_ori[ori].append(r)
        by_fam[fam].append(r)
        if fam == "Mirror" and diff in ("early", "mid"):
            mirror_em_n += 1
            if float(r["res"].get("won", 0.0)) < 0.5:
                mirror_em_losses += 1

    avg_cd = float(d.get("overall_core_dead", 4.0))
    pair_weights = []
    for (ori, fam), sub in sorted(by_pair.items()):
        n = len(sub)
        losses = sum(1 for r in sub if float(r["res"].get("won", 0.0)) < 0.5)
        cd = sum(float(r["res"].get("core_dead", 0.0)) for r in sub) / max(1, n)
        if losses >= 1 or cd >= avg_cd + 1.2:
            pair_weights.append({
                "origin": ori,
                "enemy_family": fam,
                "n_dev": n,
                "losses_dev": losses,
                "core_dead_dev": round(cd, 2),
                "extra_copies": 1,
            })

    hot_origins = [
        o for o, sub in sorted(by_ori.items())
        if (sum(1 for r in sub if float(r["res"].get("won", 0.0)) > 0.5) / max(1, len(sub))) < 0.75
    ]
    hot_families = [
        f for f, sub in sorted(by_fam.items())
        if (sum(1 for r in sub if float(r["res"].get("won", 0.0)) > 0.5) / max(1, len(sub))) < 0.72
    ]
    cfg = {
        "source_eval": str(dev_eval_json),
        "source_label": d.get("label", ""),
        "source_win_rate": d.get("equal_weighted_win_rate", 0.0),
        "source_core_dead": d.get("overall_core_dead", 0.0),
        "hot_origins": hot_origins,
        "hot_families": hot_families,
        "mirror_early_mid_boost": (mirror_em_losses > 0),
        "mirror_early_mid_stats": {"losses": mirror_em_losses, "n": mirror_em_n},
        "pair_weights": pair_weights,
    }
    out_cfg_json.parent.mkdir(parents=True, exist_ok=True)
    out_cfg_json.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    print(
        f"[Curriculum G88] WR={cfg['source_win_rate']*100:.1f}% CD={cfg['source_core_dead']:.2f} | "
        f"hot_origins={hot_origins} hot_families={hot_families} mirror_em_boost={cfg['mirror_early_mid_boost']} "
        f"pairs={len(pair_weights)} -> {out_cfg_json}",
        flush=True,
    )
    return cfg


def run_gen_val_g88(args) -> None:
    """Generate unbiased 32R true-terminal `val_crn64_gen88.zbin` (F_ENT=60, expected_afterstate=true for prior states, 100% stochastic 64-CRN rollouts)."""
    import headless_bb_rs as rs

    out_path = pathlib.Path(args.out_val)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    dev120 = pathlib.Path(args.val_bundle) if args.val_bundle else (DATA_DIR / "snapshots_dev_gen88.json")
    assert dev120.exists(), f"Missing {dev120}"
    dev_snaps = [
        json.dumps(s, separators=(",", ":"))
        for _, s in sorted(json.loads(dev120.read_text("utf-8"))["snapshots"].items())
    ]
    rs.set_expected_afterstate_prior_rs(True)
    assert rs.get_expected_afterstate_prior_rs() is True
    assert rs.F_ENT == 68 and rs.F_CAND == 36, f"Expected F_ENT=68, F_CAND=36, got {rs.F_ENT}/{rs.F_CAND}"
    _load_models("", "", args.enemy_bc, args.ebc_temp, args.ebc_aggro_prob, use_trt=False)
    n_cached = rs.g85_cache_train_snapshots(dev_snaps, 889000)
    print(
        f"[Gen-Val G88] Generating unbiased 32R true-terminal val_crn64_gen88 "
        f"(F_ENT={rs.F_ENT}, expected_afterstate=True, cached={n_cached}, val_procgen={args.val_procgen})...",
        flush=True,
    )
    t0 = time.perf_counter()
    raw_bytes, n_recs, n_scan, rs_sec = rs.g85_generate_afterstate_bytes(
        len(dev_snaps),
        0,
        args.val_procgen,
        args.nodes_per_battle,
        1,
        0,
        64,
        64,
        0.0,
        1.0,
        args.seed_base,
        0.0,
        0.0,
        32,
        0.0,
    )
    comp_path, comp_sz, dt_c = _compress_and_write(bytes(raw_bytes), out_path, level=3)
    dt = time.perf_counter() - t0
    st = _unpack_quick_stats(bytes(raw_bytes))
    print(
        f"[Gen-Val G88] DONE: recs={n_recs} scanned={n_scan} total={dt:.1f}s (rs={rs_sec:.1f}s, zlib={dt_c:.1f}s) "
        f"size={comp_sz/1e6:.2f}MB stats={st} -> {comp_path}",
        flush=True,
    )


def run_gen_ei_g88(args) -> None:
    """Gen 88 / Gen 89 EI multi-shard `.zbin v5` generation (supports `--mix-profile default` & `g89_balanced`)."""
    import headless_bb_rs as rs

    out_dir = pathlib.Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    pool, stats = load_gen88_train_pool(
        oversample_cfg_path=pathlib.Path(args.oversample_cfg) if args.oversample_cfg else None,
        telemetry_clean_json=pathlib.Path(args.telemetry_clean) if args.telemetry_clean else None,
        hard_pool_json=pathlib.Path(args.hard_pool) if args.hard_pool else None,
        mix_profile=args.mix_profile,
        extra_protected_bundles=_parse_csv_paths(args.extra_protected_bundle),
        extra_mirror_pools=_parse_csv_paths(args.extra_mirror_pool),
        extra_formation_pools=_parse_csv_paths(args.extra_formation_pool),
    )
    print(f"[Gen-EI G88] Pool stats: {stats}", flush=True)
    if args.mix_profile == "g89_balanced":
        print(
            f"[Gen-EI G89 Balanced] slots={stats['total_pool']} | "
            f"M={stats['pool_mirror']} ({stats['mirror_pct']:.1f}%) | "
            f"G+T={stats['pool_g_plus_t']} ({stats['g_plus_t_pct']:.1f}% = "
            f"G:{stats['pool_gen88_pve']}/{stats['gen88_pve_pct']:.1f}% + "
            f"T:{stats['pool_telemetry']}/{stats['telem_pct']:.1f}%) | "
            f"H={stats['pool_hard_pve']} ({stats['hard_pve_pct']:.1f}%) | "
            f"protected_md5_overlap={stats['protected_md5_overlap']} "
            f"da_viol={stats['double_armor_violations']} mor_lt3={stats['human_morale_lt3']}",
            flush=True,
        )
    rs.set_expected_afterstate_prior_rs(True)
    assert rs.get_expected_afterstate_prior_rs() is True
    assert rs.F_ENT == 68 and rs.F_CAND == 36, f"Expected F_ENT=68, F_CAND=36, got {rs.F_ENT}/{rs.F_CAND}"

    _load_models(args.onnx, args.head, args.enemy_bc, args.ebc_temp, args.ebc_aggro_prob, use_trt=True)
    n_cached = rs.g85_cache_train_snapshots(pool, args.seed_base)
    print(
        f"[Gen-EI G90] Cached {n_cached} snapshots | shards={args.n_shards} target_nodes={args.target_nodes:,} | "
        f"expected_afterstate=True dagger_prob={args.dagger_prob:.2f} trunc_prob={args.trunc_prob:.2f} "
        f"trunc0_shard_frac={args.trunc0_shard_frac:.2f} H={args.trunc_rounds} snap/proc={args.n_snap_use}/{args.n_procgen}",
        flush=True,
    )

    if args.onnx and pathlib.Path(args.onnx).exists():
        _ = rs.g85_generate_afterstate_bytes(
            4, 0, 2, 4, args.accel_mode, 4, 8, 12, 20.0, 0.18,
            args.seed_base + 99999, 260.0, args.trunc_prob, args.trunc_rounds, args.dagger_prob,
        )

    tot_nodes = 0
    trunc0_shards = 0
    trunc0_nodes = 0
    t_all = time.perf_counter()
    futs: List[concurrent.futures.Future] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as io_pool:
        for si in range(args.n_shards):
            sh_path = out_dir / f"shard_{si:04d}.zbin"
            if sh_path.exists() and not args.overwrite:
                print(f"  [shard {si:04d}] exists ({sh_path.stat().st_size/1e6:.2f}MB), skipping.", flush=True)
                continue
            sd = args.seed_base + si * 1009
            off = (si * args.n_snap_use) % max(n_cached, 1)
            is_trunc0 = (args.trunc0_shard_frac > 0.0) and (
                True if si == 0 else (int(si * args.trunc0_shard_frac + 1e-9) > int((si - 1) * args.trunc0_shard_frac + 1e-9))
            )
            cur_trunc = 0.0 if is_trunc0 else args.trunc_prob
            raw_b, n_recs, n_scan, rs_sec = rs.g85_generate_afterstate_bytes(
                args.n_snap_use,
                off,
                args.n_procgen,
                args.nodes_per_battle,
                args.accel_mode,
                args.n_screen,
                args.n_refine,
                args.n_tight,
                args.hard_delta,
                args.quiet_keep_prob,
                sd,
                args.q_abs_max,
                cur_trunc,
                args.trunc_rounds,
                args.dagger_prob,
            )
            tot_nodes += n_recs
            if is_trunc0:
                trunc0_shards += 1
                trunc0_nodes += n_recs
            while len(futs) >= 2:
                fp, sz, dt_w = futs.pop(0).result()
                print(f"    [async-io] flushed {pathlib.Path(fp).name} ({sz/1e6:.2f}MB, zlib={dt_w:.2f}s)", flush=True)
            futs.append(io_pool.submit(_compress_and_write, bytes(raw_b), sh_path, 1))
            elapsed = time.perf_counter() - t_all
            rate = tot_nodes / max(elapsed, 1e-6)
            print(
                f"  [shard {si+1:2d}/{args.n_shards} trunc={cur_trunc:.2f}] recs={n_recs} scanned={n_scan} rs={rs_sec:.1f}s "
                f"tot_nodes={tot_nodes:,} agg_rate={rate:.1f} nodes/s",
                flush=True,
            )
            if args.target_nodes > 0 and tot_nodes >= args.target_nodes:
                print(f"[Gen-EI G90] Reached target_nodes={args.target_nodes:,} (actual={tot_nodes:,}), stopping early!", flush=True)
                break
        for fut in futs:
            fp, sz, dt_w = fut.result()
            print(f"    [async-io] flushed {pathlib.Path(fp).name} ({sz/1e6:.2f}MB, zlib={dt_w:.2f}s)", flush=True)

    wall = time.perf_counter() - t_all
    print(
        f"[Gen-EI G90] COMPLETE: tot_nodes={tot_nodes:,} trunc0_shards={trunc0_shards} trunc0_nodes={trunc0_nodes:,} "
        f"({100.0*trunc0_nodes/max(1,tot_nodes):.1f}%) wall={wall:.1f}s avg_rate={tot_nodes/max(wall,1e-6):.1f} nodes/s -> {out_dir}",
        flush=True,
    )


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gen-val", action="store_true")
    ap.add_argument("--gen-ei", action="store_true")
    ap.add_argument("--make-curriculum", default="")
    ap.add_argument("--out-curriculum", default="")
    ap.add_argument("--onnx", default=str(DATA_DIR / "gen87_afterstate.onnx"))
    ap.add_argument("--head", default=str(DATA_DIR / "gen87_afterstate_head.bin"))
    ap.add_argument("--enemy-bc", default=str(DATA_DIR / "enemy_bc_v4.bin"))
    ap.add_argument("--ebc-temp", type=float, default=0.55)
    ap.add_argument("--ebc-aggro-prob", type=float, default=0.25, help="0.25 = 75%% enemy_bc_v4 + 25%% aggro")
    ap.add_argument("--out-dir", default="")
    ap.add_argument("--out-val", default="")
    ap.add_argument("--val-bundle", default="", help="Optional snapshot bundle for --gen-val (default: snapshots_dev_gen88.json)")
    ap.add_argument("--hard-pool", default="", help="Optional Gen 88.5 hard train pool enabling 45/30/15/10 4-source mix")
    ap.add_argument("--mix-profile", choices=["default", "g89_balanced", "g90_anchored"], default="default", help="Training pool mix profile (default, g89_balanced, or Gen 90 40/35/25 g90_anchored)")
    ap.add_argument("--extra-protected-bundle", default="", help="Comma-separated extra validation/protected snapshot bundle JSON paths excluded from training MD5s")
    ap.add_argument("--extra-mirror-pool", default="", help="Optional comma-separated extra contested mirror snapshot JSON paths")
    ap.add_argument("--extra-formation-pool", default="", help="Optional comma-separated extra updated-formation PvE snapshot JSON paths")
    ap.add_argument("--oversample-cfg", default="")
    ap.add_argument("--telemetry-clean", default=str(DATA_DIR / "live_telemetry_clean.json"))
    ap.add_argument("--n-shards", type=int, default=48)
    ap.add_argument("--target-nodes", type=int, default=420000)
    ap.add_argument("--n-snap-use", type=int, default=1000)
    ap.add_argument("--n-procgen", type=int, default=0, help="0 = pure 65/25/10 Gen 88 3-source mix")
    ap.add_argument("--val-procgen", type=int, default=0)
    ap.add_argument("--nodes-per-battle", type=int, default=18)
    ap.add_argument("--accel-mode", type=int, default=2)
    ap.add_argument("--n-screen", type=int, default=3)
    ap.add_argument("--n-refine", type=int, default=6)
    ap.add_argument("--n-tight", type=int, default=12)
    ap.add_argument("--hard-delta", type=float, default=15.0)
    ap.add_argument("--quiet-keep-prob", type=float, default=0.35)
    ap.add_argument("--q-abs-max", type=float, default=260.0)
    ap.add_argument("--trunc-prob", type=float, default=0.70)
    ap.add_argument("--trunc0-shard-frac", type=float, default=0.0, help="Fraction of shards forced to trunc_prob=0.0 (true terminal anchoring; Gen 90 uses 0.20)")
    ap.add_argument("--trunc-rounds", type=int, default=4)
    ap.add_argument("--dagger-prob", type=float, default=0.85)
    ap.add_argument("--seed-base", type=int, default=881001)
    ap.add_argument("--overwrite", action="store_true")
    args = ap.parse_args()

    if args.make_curriculum:
        assert args.out_curriculum
        make_curriculum_g88(pathlib.Path(args.make_curriculum), pathlib.Path(args.out_curriculum))
    elif args.gen_val:
        assert args.out_val
        run_gen_val_g88(args)
    elif args.gen_ei:
        assert args.out_dir
        run_gen_ei_g88(args)
    else:
        ap.error("Specify one of --make-curriculum, --gen-val, or --gen-ei")


if __name__ == "__main__":
    main()
