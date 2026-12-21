#!/usr/bin/env python3
"""Gen 85 Pure-Rust Cross-Origin PvE & One-Shot Blind300 Benchmark Runner (`bench_cross_origin_rs.py`).

Eliminates ALL outer Python battle-loop & JSON roundtrip divergence:
  - Runs complete battles strictly in-memory on Rust `FlatBattleState` via `headless_bb_rs.eval_battle_full_rs`
  - Shares the EXACT decision engine (`plan_b_eval::decide_plan_b_on_state`) with standalone `plan_b_server.exe`
  - Uses Stage-1 aligned physics (`[SkillSlot; 8]`, living 4-hex Banner aura, Top-20 live fixes)
  - Supports `--enemy-regime {ebc, ebc_pure, aggro, default}` (Gen 85 primary: `ebc` via `enemy_bc_v1.bin`)
  - Supports BOTH:
      * Formal serial GPU mode (`--rust-budget-ms 435 --max-sims 0`): 100% authentic wall-clock latency & sim counts
      * Fast diagnostic mode (`--rust-budget-ms 150` or `--max-sims 192`): rapid intermediate `EI-2`/`EI-3` checks
  - Emits the exact same JSON summary schema as `bench_cross_origin_gen84.py`, tagged `"engine": "pure_rust_g85"`.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import pathlib
import sys
import time
import zlib
from collections import defaultdict
from typing import Dict, List, Optional, Tuple

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.build_cross_origin_gen83 import ALL_SIX_ORIGINS

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"

SPLIT_FILES = {
    "dev48": "snapshots_dev_cross_origin_gen83.json",
    "dev96": "snapshots_dev_gen84.json",
    "dev96_g85": "snapshots_dev_gen85.json",
    "dev96_g86": "snapshots_dev_gen86.json",
    "dev120_g88": "snapshots_dev_gen88.json",
    "blind60_g88": "snapshots_blind_fast60_gen88.json",
    "mirror12_g88": "snapshots_mirror12_gen88.json",
    "hard60_g885": "snapshots_hard60_gen885.json",
    "hard_serial24_g885": "snapshots_hard_serial24_gen885.json",
    "hard_blind36_g885": "snapshots_hard_blind36_gen885.json",
    "blind_5fam_60": "snapshots_blind5fam60_gen90.json",
    "camp_blind36_gen91": "snapshots_camp_blind36_gen91.json",
    "spearwall_synergy24_gen91": "snapshots_spearwall_synergy24_gen91.json",
    "reforged_blind_154_gen92": "reforged_blind_154_gen92.json",
    "blind300_gen83": "snapshots_blind_cross_origin_gen83.json",
    "blind300_gen84": "snapshots_blind_cross_origin_gen84.json",
    "blind300_gen85": "snapshots_blind_cross_origin_gen85.json",
    "blind300_gen86": "snapshots_blind_cross_origin_gen86.json",
    "blind300_gen87": "snapshots_blind_cross_origin_gen87.json",
}

ENEMY_FAMILY_ORDER = (
    "Nobles",
    "Brigands",
    "Goblins",
    "Barbarians",
    "Undead",
    "AncientDead",
    "Ancient",
    "Necromancers",
    "Necro",
    "Draugr",
    "DraugrCrusaders",
    "PaleCrusaders",
    "Orcs",
    "SouthernNomads",
    "Southern",
    "Nomads",
    "Beasts",
    "Mirror",
)


def is_crusader_snapshot(snap: dict) -> bool:
    """Detect genuine Pale Crusader battles from enemy actor metadata (never key substring)."""
    for a in snap.get("actors", []):
        if a.get("side") in ("E", 1):
            if bool(a.get("isCrus")) or "pale_crusader" in str(a.get("cls", "")).lower():
                return True
    return False


def effective_enemy_family(snap: dict) -> str:
    """Split legacy `DraugrCrusaders` merged bucket into `PaleCrusaders` vs `Draugr` in-memory."""
    fam = str(snap.get("enemy_family", ""))
    if fam == "DraugrCrusaders":
        return "PaleCrusaders" if is_crusader_snapshot(snap) else "Draugr"
    return fam


def wilson_ci_95(wins: int, n: int) -> Tuple[float, float]:
    if n <= 0:
        return 0.0, 0.0
    z = 1.959963984540054
    phat = wins / n
    denom = 1.0 + (z * z) / n
    center = (phat + (z * z) / (2.0 * n)) / denom
    half = (z * math.sqrt((phat * (1.0 - phat) + (z * z) / (4.0 * n)) / n)) / denom
    return max(0.0, center - half), min(1.0, center + half)


def stratified_cluster_bootstrap_ci_95(
    records: List[dict], n_boot: int = 10000, seed: int = 84095
) -> Tuple[float, float]:
    """Stratified cluster bootstrap across origins/doctrines, clustering by campaign cluster."""
    if not records:
        return 0.0, 0.0
    rng = np.random.default_rng(seed)
    all_origs = list(ALL_SIX_ORIGINS) + sorted(
        {r["origin"] for r in records if r["origin"] not in ALL_SIX_ORIGINS}
    )
    by_origin_clusters: Dict[str, List[List[float]]] = {}
    for orig in all_origs:
        cmap: Dict[str, List[float]] = defaultdict(list)
        for r in records:
            if r["origin"] != orig:
                continue
            cid = str(r.get("cluster_id") or r.get("formation") or r["key"])
            cmap[cid].append(1.0 if float(r["res"].get("won", 0.0)) > 0.5 else 0.0)
        if cmap:
            by_origin_clusters[orig] = list(cmap.values())

    if not by_origin_clusters:
        return 0.0, 0.0

    strata = []
    for _orig, clist in by_origin_clusters.items():
        c_wins = np.array([sum(v) for v in clist], dtype=np.float64)
        c_ns = np.array([len(v) for v in clist], dtype=np.float64)
        strata.append((c_wins, c_ns))

    boot_means = np.zeros(n_boot, dtype=np.float64)
    for c_wins, c_ns in strata:
        m = len(c_wins)
        idx = rng.integers(0, m, size=(n_boot, m))
        w_s = c_wins[idx].sum(axis=1)
        n_s = c_ns[idx].sum(axis=1)
        boot_means += w_s / np.maximum(1.0, n_s)
    boot_means /= float(len(strata))
    lo = float(np.quantile(boot_means, 0.025))
    hi = float(np.quantile(boot_means, 0.975))
    return lo, hi


def summarize_latencies(lats: List[float], sims: List[int]) -> dict:
    if not lats:
        return {"nodes": 0, "p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "max_ms": 0.0, "avg_sims": 0.0}
    s = sorted(lats)
    return {
        "nodes": len(s),
        "p50_ms": round(s[len(s) // 2], 2),
        "p95_ms": round(s[min(len(s) - 1, int(len(s) * 0.95))], 2),
        "p99_ms": round(s[min(len(s) - 1, int(len(s) * 0.99))], 2),
        "max_ms": round(s[-1], 2),
        "avg_sims": round(sum(sims) / max(1, len(sims)), 1),
    }


def _sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest().upper()


def load_cross_origin_split_rs(split: str) -> Tuple[Dict[str, dict], List[Tuple[str, str, int]]]:
    fname = SPLIT_FILES[split]
    p = DATA_DIR / fname
    assert p.exists(), f"Missing snapshot bundle: {p}"
    d = json.loads(p.read_text("utf-8"))
    if "prior_overlap_md5_count" in d:
        assert int(d["prior_overlap_md5_count"]) == 0, f"MD5 overlap != 0 in {p}!"
    snaps = d["snapshots"]
    seed_prefix = f"g85_rs_eval:{split}"
    jobs = []
    for k in sorted(snaps.keys()):
        origin = str(snaps[k]["origin"])
        sd = (zlib.crc32(f"{seed_prefix}:{k}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append((origin, k, sd))
    return snaps, jobs


def _summarize_group(recs: List[dict]) -> dict:
    n = len(recs)
    if n <= 0:
        return {"n": 0, "wins": 0, "win_rate": 0.0, "core_dead": 0.0, "timeouts": 0, "avg_rounds": 0.0}
    wins = sum(1 for r in recs if float(r["res"].get("won", 0.0)) > 0.5)
    tos = sum(int(r["res"].get("timed_out", 0)) for r in recs)
    cd = sum(float(r["res"].get("core_dead", 0.0)) for r in recs) / n
    ar = sum(float(r["res"].get("rounds", 0)) for r in recs) / n
    return {
        "n": n,
        "wins": wins,
        "win_rate": round(wins / n, 4),
        "core_dead": round(cd, 4),
        "timeouts": tos,
        "avg_rounds": round(ar, 2),
    }


def run_eval_rs(args) -> dict:
    import headless_bb_rs as rs

    snaps, jobs = load_cross_origin_split_rs(args.split)
    # Deterministic per-(split, key) seeds are already assigned in load_cross_origin_split_rs BEFORE filtering.
    excluded_crusaders = 0
    if args.exclude_crusaders:
        kept_jobs = []
        for j in jobs:
            if is_crusader_snapshot(snaps[j[1]]):
                excluded_crusaders += 1
            else:
                kept_jobs.append(j)
        jobs = kept_jobs
        if excluded_crusaders > 0:
            print(f"[Filter] --exclude-crusaders dropped {excluded_crusaders} PaleCrusader battles (kept {len(jobs)})", flush=True)
    if args.family_filter:
        fset = {x.strip().lower() for x in args.family_filter.split(",") if x.strip()}
        jobs = [j for j in jobs if effective_enemy_family(snaps[j[1]]).lower() in fset]
    if args.key_filter_json:
        kf_raw = json.loads(pathlib.Path(args.key_filter_json).read_text("utf-8"))
        kset = set(kf_raw["snapshots"].keys()) if isinstance(kf_raw, dict) and "snapshots" in kf_raw else set(kf_raw)
        jobs = [j for j in jobs if j[1] in kset]
    if args.limit > 0:
        jobs = jobs[: args.limit]

    # Configure Enemy BC cleanly according to `--enemy-regime` & `--enemy-bc`
    ebc_tag = "none"
    if args.enemy_bc and args.enemy_bc.upper() == "CLEAR":
        rs.ebc_clear_model()
        ebc_tag = "CLEARED"
    elif args.enemy_bc:
        ep = pathlib.Path(args.enemy_bc)
        assert ep.exists(), f"Missing Enemy BC model: {ep}"
        ok = rs.ebc_load_model(str(ep))
        assert ok, f"Failed to load Enemy BC model: {ep}"
        ebc_tag = f"{ep.name} ({_sha256_file(ep)[:12]})"
    elif args.enemy_regime in ("ebc", "ebc_pure"):
        if "g90" in args.split or "gen90" in args.split or args.split == "blind_5fam_60":
            def_name = "enemy_bc_v4.5.bin"
        elif "g88" in args.split or "gen88" in args.split or args.arm == "planb_g88":
            def_name = "enemy_bc_v4.bin"
        elif "g87" in args.split or "gen87" in args.split or args.arm == "planb_g87":
            def_name = "enemy_bc_v3.bin"
        elif "g86" in args.split or "gen86" in args.split:
            def_name = "enemy_bc_v2.bin"
        else:
            def_name = "enemy_bc_v1.bin"
        def_ebc = DATA_DIR / def_name
        assert def_ebc.exists(), f"Missing default Enemy BC model: {def_ebc}"
        ok = rs.ebc_load_model(str(def_ebc))
        assert ok, f"Failed to load default Enemy BC model: {def_ebc}"
        ebc_tag = f"{def_ebc.name} ({_sha256_file(def_ebc)[:12]})"
    else:
        rs.ebc_clear_model()
        ebc_tag = "none(handwritten)"

    if hasattr(rs, "ebc_clear_outer_model"):
        if args.outer_enemy_bc:
            oep = pathlib.Path(args.outer_enemy_bc)
            assert oep.exists(), f"Missing outer Enemy BC model: {oep}"
            assert rs.ebc_load_outer_model(str(oep)), f"Failed to load outer Enemy BC model: {oep}"
            ebc_tag += f" | outer={oep.name} ({_sha256_file(oep)[:12]})"
        else:
            rs.ebc_clear_outer_model()

    model_str = "PlanA_PureRust"
    is_planb = args.arm != "plana"
    if is_planb:
        from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference

        if args.onnx_path and args.head_path:
            ox_p, hd_p = pathlib.Path(args.onnx_path), pathlib.Path(args.head_path)
        elif args.arm == "planb_g83":
            ox_p, hd_p = DATA_DIR / "gen83_afterstate_9m.onnx", DATA_DIR / "gen83_afterstate_head.bin"
        elif args.arm == "planb_g84":
            ox_p, hd_p = DATA_DIR / "gen84_afterstate_10m.onnx", DATA_DIR / "gen84_afterstate_head.bin"
        elif args.arm == "planb_g86":
            ox_p, hd_p = DATA_DIR / "gen86_afterstate.onnx", DATA_DIR / "gen86_afterstate_head.bin"
        elif args.arm == "planb_g87":
            ox_p, hd_p = DATA_DIR / "gen87_afterstate.onnx", DATA_DIR / "gen87_afterstate_head.bin"
        elif args.arm == "planb_g88":
            ox_p, hd_p = DATA_DIR / "gen88_afterstate.onnx", DATA_DIR / "gen88_afterstate_head.bin"
        else:
            ox_p, hd_p = DATA_DIR / "gen85_afterstate.onnx", DATA_DIR / "gen85_afterstate_head.bin"
        assert ox_p.exists() and hd_p.exists(), f"Missing ONNX/head files: {ox_p} / {hd_p}"
        ranker = Gen79AfterstateInference(
            onnx_path=ox_p,
            head_path=hd_p,
            prefer_trt=not args.no_trt,
        )
        model_str = f"{ox_p.name} (sha256={_sha256_file(ox_p)[:12]}) | {getattr(ranker, 'ort_info', '')}"

    eff_max_cands = int(args.max_cands) if args.max_cands > 0 else (24 if args.arm == "planb_g83" else 32)
    eff_use_u_pve = bool(args.use_u_pve) and (not args.no_u_pve)
    eff_pure_pb = bool(args.pure_plan_b)
    eff_macro = "strict_lcb" if args.non_pale_macro == "auto" else args.non_pale_macro
    eff_depth = int(args.puct_max_depth) if args.puct_max_depth > 0 else (8 if args.rust_budget_ms >= 220 else 6)

    if args.expected_afterstate == "1":
        eff_exp_after = True
    elif args.expected_afterstate == "0":
        eff_exp_after = False
    else:
        eff_exp_after = (args.arm == "planb_g88")

    rs_cfg = {
        "arm": "planb" if is_planb else "plana",
        "exclude_crusaders": bool(args.exclude_crusaders),
        "excluded_crusader_count": int(excluded_crusaders),
        "expected_afterstate": eff_exp_after,
        "rust_budget_ms": int(args.rust_budget_ms),
        "max_sims": int(args.max_sims),
        "n_beliefs": int(args.n_beliefs),
        "max_cands": eff_max_cands,
        "use_u_pve": eff_use_u_pve,
        "pure_plan_b_mode": eff_pure_pb,
        "tie_eps": float(args.tie_eps),
        "atomic_accept_margin": float(args.atomic_margin),
        "pale_accept_margin": float(args.pale_margin),
        "mentor_k_mult": 1.65,
        "leaf_mode": int(args.leaf_mode),
        "leaf_blend_w": float(args.leaf_blend_w),
        "leaf_horizon": int(args.leaf_horizon),
        "puct_max_depth": eff_depth,
        "non_pale_macro_mode": eff_macro,
        "dynamic_critical_budget": bool(args.dynamic_critical_budget),
        "critical_rust_budget_ms": int(args.critical_rust_budget_ms),
        "max_rounds": int(args.max_rounds),
        "search_max_round": 99,
        "enemy_regime": str(args.enemy_regime),
        "search_enemy_aggro_mode": int(args.search_enemy_aggro_mode),
        "enable_macro_regime": not args.disable_macro,
        "enable_micro_search": True,
        "broad_atomic_triggers": True,
        "scale_dynamic_budget": not args.no_dynamic_budget_scale,
        "g82_living_tactics": True,
        "g83_tac_mask": 0,
        "enable_fast_screen": bool(args.enable_fast_screen) and (not args.no_fast_screen),
        "fast_screen_p0": float(args.fast_screen_p0),
        "fast_screen_p2_max": float(args.fast_screen_p2_max),
        "fast_screen_v_win": float(args.fast_screen_v_win),
        "gate_mode": str(args.gate_mode),
        "eb_z": float(args.eb_z),
        "eb_min_adv": float(args.eb_min_adv),
        "s2_brake_slot": not bool(args.no_s2_brake_slot),
        "s2_halving": bool(args.s2_halving),
        "core_tiebreak": bool(args.core_tiebreak),
        "phase_eb": bool(args.phase_eb),
        "wide_budget": bool(args.wide_budget),
        "exclude_crusaders": bool(args.exclude_crusaders),
        "excluded_crusader_count": int(excluded_crusaders),
        "expected_afterstate": eff_exp_after,
        "soft_guardrails": not bool(args.no_soft_guardrails),
    }
    rs_cfg_json = json.dumps(rs_cfg, separators=(",", ":"))
    eff_workers = (
        int(args.batch_workers)
        if int(args.batch_workers) > 0
        else (12 if (is_planb and int(args.max_sims) > 0) else 1)
    )

    mode_tag = (
        f"CONCURRENT(w={eff_workers},sims={args.max_sims})"
        if eff_workers > 1
        else (
            f"FAST(rs={args.rust_budget_ms}ms,max_sims={args.max_sims})"
            if (args.max_sims > 0 or args.rust_budget_ms < 400)
            else f"FORMAL_SERIAL_GPU(rs={args.rust_budget_ms}ms)"
        )
    )
    gate_tag = (
        f"EB(z={args.eb_z},tie={args.tie_eps},min={args.eb_min_adv})"
        if args.gate_mode == "eb"
        else f"margin({args.atomic_margin}/{args.pale_margin})"
    )
    fs_tag = f"FS(p0={args.fast_screen_p0})" if rs_cfg["enable_fast_screen"] else "FS=OFF"
    print(
        f"=== [GEN88 PURE-RUST CROSS-ORIGIN EVAL] split={args.split} (n={len(jobs)}) | arm={args.arm} | "
        f"{mode_tag} | exp_after={int(eff_exp_after)} | enemy={args.enemy_regime} ({ebc_tag}) | K={eff_max_cands} | {gate_tag} | {fs_tag} | "
        f"leaf={args.leaf_mode}(w={args.leaf_blend_w},H={args.leaf_horizon}) | {model_str} ===",
        flush=True,
    )

    t_all = time.perf_counter()
    records: List[dict] = []
    all_lats: List[float] = []
    all_sims: List[int] = []
    tot_nodes = 0
    tot_fs_skips = 0
    tot_ov = 0
    tot_cons = 0
    tot_crit_ext = 0
    tot_fallbacks = 0
    tot_macro_sw = 0
    tot_2nd = 0
    max_depth_all = 0

    chunk_sz = max(eff_workers * 4, 48) if eff_workers > 1 else 1
    for start_i in range(0, len(jobs), chunk_sz):
        chunk_jobs = jobs[start_i : start_i + chunk_sz]
        if eff_workers > 1:
            s_strs = [json.dumps(snaps[k], separators=(",", ":")) for (_, k, _) in chunk_jobs]
            s_sds = [int(sd) for (_, _, sd) in chunk_jobs]
            raw_list = json.loads(rs.eval_battles_batch_rs(s_strs, s_sds, rs_cfg_json, eff_workers))
        else:
            origin0, k0, sd0 = chunk_jobs[0]
            s_str0 = json.dumps(snaps[k0], separators=(",", ":"))
            raw_list = [json.loads(rs.eval_battle_full_rs(s_str0, int(sd0), rs_cfg_json))]

        for (origin, k, sd), raw in zip(chunk_jobs, raw_list):
            snap = snaps[k]
            lats = [float(x) for x in raw.pop("latencies_ms", [])]
            sims = [int(x) for x in raw.pop("sims_per_node", [])]
            nodes = int(raw.pop("nodes", 0))
            fs_sk = int(raw.pop("fast_screen_skips", 0))
            ov = int(raw.pop("overrides", 0))
            cons = int(raw.pop("consensus_top1_count", 0))
            cext = int(raw.pop("critical_ext", 0))
            afb = int(raw.pop("atomic_fallbacks", 0))
            msw = int(raw.pop("macro_switches", 0))
            s2 = int(raw.pop("second_action_searches", 0))
            md = int(raw.pop("max_depth", 0))
            ws = float(raw.pop("wall_sec", 0.0))

            all_lats.extend(lats)
            all_sims.extend(sims)
            tot_nodes += nodes
            tot_fs_skips += fs_sk
            tot_ov += ov
            tot_cons += cons
            tot_crit_ext += cext
            tot_fallbacks += afb
            tot_macro_sw += msw
            tot_2nd += s2
            max_depth_all = max(max_depth_all, md)

            records.append(
                {
                    "key": k,
                    "origin": origin,
                    "hard_group": str(snap.get("hard_group", "")),
                    "difficulty": str(snap.get("difficulty", "")),
                    "formation": str(snap.get("formation", "")),
                    "cluster_id": str(snap.get("cluster_id") or f"{origin}:{snap.get('formation', '')}"),
                    "enemy_family": effective_enemy_family(snap),
                    "raw_enemy_family": str(snap.get("enemy_family", "")),
                    "seed": sd,
                    "res": raw,
                    "wall_sec": round(ws, 3),
                    "nodes": nodes,
                    "fast_screen_skips": fs_sk,
                    "overrides": ov,
                    "macro_switches": msw,
                    "second_action_searches": s2,
                    "critical_ext": cext,
                    "atomic_fallbacks": afb,
                    "max_depth": md,
                }
            )

        done_n = len(records)
        if eff_workers > 1 or done_n % 8 == 0 or done_n == len(jobs):
            cur_w = sum(1 for r in records if float(r["res"].get("won", 0.0)) > 0.5)
            orc_r = [r for r in records if r["enemy_family"] == "Orcs"]
            orc_w = sum(1 for r in orc_r if float(r["res"].get("won", 0.0)) > 0.5)
            cur_cd = sum(float(r["res"].get("core_dead", 0.0)) for r in records) / max(1, done_n)
            print(
                f"  [{done_n:3d}/{len(jobs)}] W={cur_w}/{done_n} ({cur_w/done_n*100:5.1f}%) | "
                f"CD={cur_cd:.2f} | Orcs={orc_w}/{len(orc_r)} | elapsed={time.perf_counter()-t_all:.1f}s",
                flush=True,
            )

    per_origin_summary: Dict[str, dict] = {}
    all_origins = list(ALL_SIX_ORIGINS) + sorted(
        {r["origin"] for r in records if r["origin"] not in ALL_SIX_ORIGINS}
    )
    for orig in all_origins:
        sub = [r for r in records if r["origin"] == orig]
        if not sub:
            continue
        st = _summarize_group(sub)
        lo, hi = wilson_ci_95(st["wins"], st["n"])
        st["wilson_95"] = [round(lo, 4), round(hi, 4)]
        per_origin_summary[orig] = st

    per_family_summary: Dict[str, dict] = {}
    all_fams = list(ENEMY_FAMILY_ORDER) + sorted(
        {r["enemy_family"] for r in records if r["enemy_family"] not in ENEMY_FAMILY_ORDER}
    )
    for fam in all_fams:
        sub = [r for r in records if r["enemy_family"] == fam]
        if not sub:
            continue
        st = _summarize_group(sub)
        lo, hi = wilson_ci_95(st["wins"], st["n"])
        st["wilson_95"] = [round(lo, 4), round(hi, 4)]
        per_family_summary[fam] = st

    all_st = _summarize_group(records)
    tot_wins = all_st["wins"]
    tot_n = all_st["n"]
    ov_lo, ov_hi = wilson_ci_95(tot_wins, tot_n)
    boot_lo, boot_hi = stratified_cluster_bootstrap_ci_95(records)
    eq_mean_wr = sum(v["win_rate"] for v in per_origin_summary.values()) / max(1, len(per_origin_summary))
    weakest_orig = min(per_origin_summary.keys(), key=lambda o: per_origin_summary[o]["win_rate"])
    lat_st = summarize_latencies(all_lats, all_sims)
    ov_rate = tot_ov / max(1, tot_nodes)
    cons_rate = tot_cons / max(1, tot_nodes)
    fs_rate = tot_fs_skips / max(1, tot_nodes)
    searched_nodes = max(1, tot_nodes - tot_fs_skips)
    eff_ov_rate = tot_ov / searched_nodes
    crit_rate = tot_crit_ext / max(1, tot_nodes)
    fb_rate = tot_fallbacks / max(1, tot_ov)

    print("\n" + "=" * 92)
    print(f"PURE-RUST CROSS-ORIGIN SUMMARY [{args.label or args.arm}] split={args.split} enemy={args.enemy_regime}")
    print("=" * 92)
    for orig in all_origins:
        if orig not in per_origin_summary:
            continue
        v = per_origin_summary[orig]
        print(
            f"  Origin {orig:16s}: W={v['wins']:2d}/{v['n']:2d} ({v['win_rate']*100:5.1f}%) | "
            f"CD={v['core_dead']:.2f} | TO={v['timeouts']:2d} | Rnd={v['avg_rounds']:.1f}"
        )
    print("-" * 92)
    for fam, v in per_family_summary.items():
        print(
            f"  Family {fam:16s}: W={v['wins']:2d}/{v['n']:2d} ({v['win_rate']*100:5.1f}%) | "
            f"CD={v['core_dead']:.2f} | TO={v['timeouts']:2d} | Rnd={v['avg_rounds']:.1f}"
        )
    print("-" * 92)
    print(
        f"  OVERALL (equal-6): {eq_mean_wr*100:.2f}% | Raw: {tot_wins}/{tot_n} ({tot_wins/max(1,tot_n)*100:.2f}%) | "
        f"Wilson 95%=[{ov_lo*100:.2f}%, {ov_hi*100:.2f}%] | Cluster-Boot 95%=[{boot_lo*100:.2f}%, {boot_hi*100:.2f}%]"
    )
    print(
        f"  CoreDead={all_st['core_dead']:.3f} | Timeouts={all_st['timeouts']} | Weakest={weakest_orig} "
        f"({per_origin_summary[weakest_orig]['win_rate']*100:.1f}%) | MaxDepth={max_depth_all} | MacroSw={tot_macro_sw}"
    )
    print(
        f"  Telemetry: nodes={lat_st['nodes']} (FS_skip={tot_fs_skips} {fs_rate*100:.1f}%) "
        f"P50={lat_st['p50_ms']:.1f}ms P95={lat_st['p95_ms']:.1f}ms "
        f"P99={lat_st['p99_ms']:.1f}ms Max={lat_st['max_ms']:.1f}ms AvgSims={lat_st['avg_sims']:.1f} | "
        f"EffOv={eff_ov_rate*100:.1f}% TotOv={ov_rate*100:.1f}% ConsTop1={cons_rate*100:.1f}% CritExt={crit_rate*100:.1f}% "
        f"Fallback={tot_fallbacks} ({fb_rate*100:.2f}%) | Wall={time.perf_counter()-t_all:.1f}s"
    )
    if args.split.startswith("blind300"):
        print(
            f"  [HONEST BLIND300 VERDICT] >75% (>=226/300): {'PASS' if tot_wins >= 226 else 'MISS'} | "
            f">=80% (>=240/300): {'PASS' if tot_wins >= 240 else 'MISS'} | "
            f"CoreDead<3.80: {'PASS' if all_st['core_dead'] < 3.80 else 'MISS'} | "
            f"Bootstrap LB={boot_lo*100:.2f}% | Wilson LB={ov_lo*100:.2f}%"
        )

    paired_cmp = None
    if args.compare_json and pathlib.Path(args.compare_json).exists():
        ref_d = json.loads(pathlib.Path(args.compare_json).read_text("utf-8"))
        ref_eng = ref_d.get("engine", "legacy_python")
        if ref_eng != "pure_rust_g85":
            print(f"  [WARNING] Ref JSON `{args.compare_json}` has engine={ref_eng} != pure_rust_g85; DO NOT mix cross-engine win rates!", flush=True)
        ref_map = {r["key"]: r for r in ref_d.get("records", [])}
        l2w = w2l = same_w = same_l = 0
        orc_l2w = orc_w2l = ud_l2w = ud_w2l = 0
        cd_diffs = []
        for r in records:
            rr = ref_map.get(r["key"])
            if rr is None:
                continue
            w_new = float(r["res"].get("won", 0.0)) > 0.5
            w_old = float(rr["res"].get("won", 0.0)) > 0.5
            fam = r["enemy_family"]
            if (not w_old) and w_new:
                l2w += 1
                if fam == "Orcs":
                    orc_l2w += 1
                elif fam == "Undead":
                    ud_l2w += 1
            elif w_old and (not w_new):
                w2l += 1
                if fam == "Orcs":
                    orc_w2l += 1
                elif fam == "Undead":
                    ud_w2l += 1
            elif w_old and w_new:
                same_w += 1
            else:
                same_l += 1
            cd_diffs.append(float(r["res"].get("core_dead", 0)) - float(rr["res"].get("core_dead", 0)))
        n_p = max(1, l2w + w2l + same_w + same_l)
        d_wr = (l2w - w2l) / n_p
        se_wr = math.sqrt(max(0.0, (l2w + w2l) - (l2w - w2l) ** 2 / n_p)) / n_p
        paired_cmp = {
            "ref_label": ref_d.get("label", args.compare_json),
            "ref_engine": ref_eng,
            "n_paired": n_p,
            "L_to_W": l2w,
            "W_to_L": w2l,
            "net_wins": l2w - w2l,
            "delta_win_rate": round(d_wr, 4),
            "delta_wr_95_ci": [round(d_wr - 1.96 * se_wr, 4), round(d_wr + 1.96 * se_wr, 4)],
            "delta_core_dead": round(sum(cd_diffs) / max(1, len(cd_diffs)), 4),
            "orcs_L_to_W": orc_l2w,
            "orcs_W_to_L": orc_w2l,
            "undead_L_to_W": ud_l2w,
            "undead_W_to_L": ud_w2l,
        }
        print(f"  Paired vs [{paired_cmp['ref_label']}]: {paired_cmp}", flush=True)

    out_bundle = {
        "engine": "pure_rust_g85",
        "label": args.label or args.arm,
        "split": args.split,
        "arm": args.arm,
        "enemy_regime": args.enemy_regime,
        "enemy_bc": ebc_tag,
        "rust_budget_ms": int(args.rust_budget_ms),
        "max_sims": int(args.max_sims),
        "dynamic_critical_budget": bool(args.dynamic_critical_budget),
        "critical_rust_budget_ms": int(args.critical_rust_budget_ms),
        "n_beliefs": int(args.n_beliefs),
        "max_cands": eff_max_cands,
        "use_u_pve": eff_use_u_pve,
        "pure_plan_b_mode": eff_pure_pb,
        "tie_eps": float(args.tie_eps),
        "atomic_margin": float(args.atomic_margin),
        "pale_margin": float(args.pale_margin),
        "leaf_mode": int(args.leaf_mode),
        "leaf_blend_w": float(args.leaf_blend_w),
        "leaf_horizon": int(args.leaf_horizon),
        "non_pale_macro": eff_macro,
        "model": model_str,
        "equal_weighted_win_rate": round(eq_mean_wr, 4),
        "overall_wins": tot_wins,
        "overall_n": tot_n,
        "overall_wilson_95": [round(ov_lo, 4), round(ov_hi, 4)],
        "overall_cluster_bootstrap_95": [round(boot_lo, 4), round(boot_hi, 4)],
        "weakest_origin": weakest_orig,
        "weakest_origin_win_rate": per_origin_summary[weakest_orig]["win_rate"],
        "overall_core_dead": round(all_st["core_dead"], 4),
        "total_timeouts": all_st["timeouts"],
        "max_tree_depth": max_depth_all,
        "macro_switches": tot_macro_sw,
        "second_action_searches": tot_2nd,
        "override_rate": round(ov_rate, 4),
        "consensus_top1_rate": round(cons_rate, 4),
        "effective_override_rate": round(eff_ov_rate, 4),
        "fast_screen_skips": tot_fs_skips,
        "fast_screen_skip_rate": round(fs_rate, 4),
        "gate_mode": str(args.gate_mode),
        "eb_z": float(args.eb_z),
        "eb_min_adv": float(args.eb_min_adv),
        "s2_brake_slot": not bool(args.no_s2_brake_slot),
        "s2_halving": bool(args.s2_halving),
        "core_tiebreak": bool(args.core_tiebreak),
        "wide_budget": bool(args.wide_budget),
        "phase_eb": bool(args.phase_eb),
        "zero_cd_wins": sum(1 for r in records if float(r["res"].get("won", 0.0)) > 0.5 and float(r["res"].get("core_dead", 0.0)) == 0.0),
        "severe_losses": sum(1 for r in records if float(r["res"].get("won", 0.0)) <= 0.5 or int(r["res"].get("p_dead", 0)) * 2 >= max(1, int(r["res"].get("p_init_start", 1)))),
        "per_hard_group": {
            g: _summarize_group([r for r in records if r.get("hard_group") == g])
            for g in sorted({r.get("hard_group", "") for r in records if r.get("hard_group")})
        },
        "exclude_crusaders": bool(args.exclude_crusaders),
        "excluded_crusader_count": int(excluded_crusaders),
        "expected_afterstate": eff_exp_after,
        "batch_workers": eff_workers,
        "critical_ext_rate": round(crit_rate, 4),
        "atomic_fallbacks": tot_fallbacks,
        "atomic_fallback_rate": round(fb_rate, 5),
        "per_origin": per_origin_summary,
        "per_family": per_family_summary,
        "telemetry": lat_st,
        "paired_comparison": paired_cmp,
        "wall_sec": round(time.perf_counter() - t_all, 2),
        "records": records,
    }
    if os.environ.get("PLANB_PROFILE", "").strip() in ("1", "true", "TRUE", "yes") and hasattr(rs, "planb_profile_summary_rs"):
        prof_j = json.loads(rs.planb_profile_summary_rs())
        out_bundle["runtime_profile"] = prof_j
        print(f"  [Release 500ms Profile] {prof_j}", flush=True)
    if args.out_json:
        out_p = pathlib.Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(out_bundle, indent=2), encoding="utf-8")
        print(f"Saved results to {out_p}", flush=True)
    return out_bundle


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=list(SPLIT_FILES.keys()), default="dev96_g85")
    ap.add_argument("--arm", choices=["plana", "planb_g83", "planb_g84", "planb_g85", "planb_g86", "planb_g87", "planb_g88"], required=True)
    ap.add_argument("--expected-afterstate", choices=["auto", "0", "1"], default="auto", help="Deterministic expected afterstate prior mode (auto: 1 for planb_g88, 0 for frozen g83..g87)")
    ap.add_argument("--label", default="")
    ap.add_argument("--rust-budget-ms", type=int, default=435)
    ap.add_argument("--max-sims", type=int, default=0, help="0 = wall-clock mode; >0 = fast fixed-sim diagnostic cap")
    ap.add_argument("--batch-workers", type=int, default=0, help="0 = auto (8 when max-sims>0 & planb, else 1)")
    ap.add_argument("--enable-fast-screen", action="store_true")
    ap.add_argument("--no-fast-screen", action="store_true")
    ap.add_argument("--fast-screen-p0", type=float, default=0.72)
    ap.add_argument("--fast-screen-p2-max", type=float, default=0.24)
    ap.add_argument("--fast-screen-v-win", type=float, default=0.925)
    ap.add_argument("--gate-mode", choices=["eb", "legacy_margin"], default="eb")
    ap.add_argument("--eb-z", type=float, default=0.75)
    ap.add_argument("--eb-min-adv", type=float, default=0.50)
    ap.add_argument("--no-s2-brake-slot", action="store_true", help="Disable Gen 87 Stage-2 A-Class Brake Slot (default ON)")
    ap.add_argument("--s2-halving", action="store_true", help="Enable Gen 87 Stage-2 B-Class Sequential Halving (Top-8 -> Top-3)")
    ap.add_argument("--core-tiebreak", action="store_true", help="Enable core-loss near-tie tiebreak")
    ap.add_argument("--wide-budget", action="store_true", help="Enable tiered wide budget (260-3400 ms)")
    ap.add_argument("--phase-eb", action="store_true", help="Enable Gen 87 Scheme 1 continuous g_open phase-adaptive EB modulation")
    ap.add_argument("--no-soft-guardrails", action="store_true", help="Disable Gen 87 empirical soft heuristics for Stage 3.2 guardrail ablation")
    ap.add_argument("--dynamic-critical-budget", action="store_true")
    ap.add_argument("--critical-rust-budget-ms", type=int, default=720)
    ap.add_argument("--n-beliefs", type=int, default=16)
    ap.add_argument("--puct-max-depth", type=int, default=0, help="0 = auto (8 if budget>=220 else 6)")
    ap.add_argument("--max-rounds", type=int, default=32)
    ap.add_argument("--max-cands", type=int, default=0, help="0 = auto (24 for g83, 32 for g84/g85)")
    ap.add_argument("--use-u-pve", action="store_true")
    ap.add_argument("--no-u-pve", action="store_true")
    ap.add_argument("--pure-plan-b", action="store_true")
    ap.add_argument("--tie-eps", type=float, default=0.50)
    ap.add_argument("--atomic-margin", type=float, default=7.6)
    ap.add_argument("--pale-margin", type=float, default=7.2)
    ap.add_argument("--leaf-mode", type=int, default=4)
    ap.add_argument("--leaf-blend-w", type=float, default=0.25)
    ap.add_argument("--leaf-horizon", type=int, default=5)
    ap.add_argument("--non-pale-macro", default="auto")
    ap.add_argument("--disable-macro", action="store_true")
    ap.add_argument("--no-dynamic-budget-scale", action="store_true")
    ap.add_argument("--enemy-regime", choices=["ebc", "ebc_pure", "aggro", "default"], default="ebc")
    ap.add_argument("--search-enemy-aggro-mode", type=int, default=0)
    ap.add_argument("--enemy-bc", default="", help="Path to enemy_bc_v1.bin, or CLEAR")
    ap.add_argument("--outer-enemy-bc", default="", help="Optional separate outer ground-truth Enemy BC model for paired inner-vs-inner A/B")
    ap.add_argument("--onnx-path", default="")
    ap.add_argument("--head-path", default="")
    ap.add_argument("--no-trt", action="store_true")
    ap.add_argument("--family-filter", default="")
    ap.add_argument("--exclude-crusaders", action="store_true", help="Exclude PaleCrusader battles in-memory after paired seed assignment")
    ap.add_argument("--key-filter-json", default="", help="Optional JSON file (snapshot bundle or key list) filtering keys while preserving exact split paired seeds")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--compare-json", default="")
    ap.add_argument("--out-json", default="")
    args = ap.parse_args()
    run_eval_rs(args)


if __name__ == "__main__":
    main()
