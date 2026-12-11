#!/usr/bin/env python3
"""Gen 84 Cross-Origin PvE, Ablation, and One-Shot Blind300 Benchmark Runner.

Supports:
  - Splits: `dev96` (`snapshots_dev_gen84.json`), `dev48` (`snapshots_dev_cross_origin_gen83.json`),
    `blind300_gen83` (read-only historical anchor), and `blind300_gen84` (`snapshots_blind_cross_origin_gen84.json`).
  - Arms: `plana`, `planb_g82`, `planb_g83` (Frozen Gen 83 baseline), `planb_g84`.
  - Clean Stage 2 & Stage 3 single-factor ablation toggles:
      * `--max-cands` (`24` vs `32`),
      * `--use-u-pve` / `--no-u-pve` (asymmetric PvE utility vs symmetric `Q_sym`),
      * `--pure-plan-b` & `--tie-eps` (`0.0`, `0.35`, `1.0`),
      * `--leaf-mode` (`4`, `5`, `6`), `--leaf-blend-w`, `--leaf-horizon`,
      * `--dynamic-critical-budget` (standard `500 ms` vs dynamic `500/780 ms`).
  - Full statistical reporting:
      * Equal-weighted 6-origin natural win rate, overall `W/N`, Wilson 95% CI,
      * Stratified Cluster-Bootstrap 95% CI (10,000 replicates grouped by `(origin, formation/difficulty)`),
      * Per-origin & weakest-origin breakdown,
      * Per-enemy-family breakdown (explicitly isolating `Orcs` and `Undead`),
      * `CoreDead`, timeouts, latency `P50/P95/P99/Max`, `AvgSims/node`, override rate, and critical-turn extension rate,
      * Paired battle-by-battle comparison (`L->W`, `W->L`, Orcs `L->W`/`W->L`, delta `CoreDead`).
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

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.build_cross_origin_gen83 import ALL_SIX_ORIGINS
from tools.headless_bb.cli_bench import load_gen75_anchor, summarize_results, undead_gate_score
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.policies.params import GEN82_POLICY_VERSION, GEN83_POLICY_VERSION

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"

SPLIT_FILES = {
    "dev48": "snapshots_dev_cross_origin_gen83.json",
    "dev96": "snapshots_dev_gen84.json",
    "dev96_g85": "snapshots_dev_gen85.json",
    "dev96_g86": "snapshots_dev_gen86.json",
    "blind300_gen83": "snapshots_blind_cross_origin_gen83.json",
    "blind300_gen84": "snapshots_blind_cross_origin_gen84.json",
    "blind300_gen85": "snapshots_blind_cross_origin_gen85.json",
    "blind300_gen86": "snapshots_blind_cross_origin_gen86.json",
    "blind300_gen87": "snapshots_blind_cross_origin_gen87.json",
}

ENEMY_FAMILY_ORDER = ("Orcs", "Undead", "Nomads", "Nobles", "Southern", "Beasts", "Goblins")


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
    """Stratified cluster bootstrap across origins, clustering by campaign cluster (`cluster_id` or `formation`)."""
    if not records:
        return 0.0, 0.0
    rng = np.random.default_rng(seed)
    by_origin_clusters: Dict[str, List[List[float]]] = {}
    for orig in ALL_SIX_ORIGINS:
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

    # Pre-pack cluster totals & counts per stratum for fast vectorized bootstrap
    strata = []
    for orig, clist in by_origin_clusters.items():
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


def load_cross_origin_split(split: str) -> Tuple[Dict[str, dict], List[Tuple[str, str, int]]]:
    fname = SPLIT_FILES[split]
    p = DATA_DIR / fname
    assert p.exists(), f"Missing snapshot bundle: {p}"
    d = json.loads(p.read_text("utf-8"))
    if "prior_overlap_md5_count" in d:
        assert int(d["prior_overlap_md5_count"]) == 0, f"MD5 overlap != 0 in {p}!"
    snaps = d["snapshots"]
    seed_prefix = "g83_eval:blind300" if split == "blind300_gen83" else (
        "g83_eval:dev" if split == "dev48" else f"g84_eval:{split}"
    )
    jobs = []
    for k in sorted(snaps.keys()):
        origin = str(snaps[k]["origin"])
        sd = (zlib.crc32(f"{seed_prefix}:{k}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append((origin, k, sd))
    return snaps, jobs


def run_eval(args) -> dict:
    if args.arm == "planb_g82":
        os.environ["BB_FORCE_GEN82"] = "1"
        os.environ.pop("BB_FORCE_GEN83", None)
        eff_macro = "off" if args.non_pale_macro == "auto" else args.non_pale_macro
        eff_pol_ver = GEN82_POLICY_VERSION if args.policy_version == "auto" else args.policy_version
    elif args.arm == "planb_g83":
        os.environ.pop("BB_FORCE_GEN82", None)
        os.environ["BB_FORCE_GEN83"] = "1"
        eff_macro = "strict_lcb" if args.non_pale_macro == "auto" else args.non_pale_macro
        eff_pol_ver = GEN83_POLICY_VERSION if args.policy_version == "auto" else args.policy_version
    elif args.arm == "planb_g84":
        os.environ.pop("BB_FORCE_GEN82", None)
        os.environ.pop("BB_FORCE_GEN83", None)
        os.environ["BB_FORCE_GEN84"] = "1"
        eff_macro = "strict_lcb" if args.non_pale_macro == "auto" else args.non_pale_macro
        eff_pol_ver = GEN83_POLICY_VERSION if args.policy_version == "auto" else args.policy_version
    elif args.arm == "planb_g85":
        os.environ.pop("BB_FORCE_GEN82", None)
        os.environ.pop("BB_FORCE_GEN83", None)
        os.environ.pop("BB_FORCE_GEN84", None)
        eff_macro = "strict_lcb" if args.non_pale_macro == "auto" else args.non_pale_macro
        eff_pol_ver = GEN83_POLICY_VERSION if args.policy_version == "auto" else args.policy_version
    else:
        eff_macro = "off" if args.non_pale_macro == "auto" else args.non_pale_macro
        eff_pol_ver = GEN83_POLICY_VERSION if args.policy_version == "auto" else args.policy_version
    args.non_pale_macro = eff_macro
    args.policy_version = eff_pol_ver

    snaps, jobs = load_cross_origin_split(args.split)
    if args.family_filter:
        fset = {x.strip().lower() for x in args.family_filter.split(",") if x.strip()}
        jobs = [j for j in jobs if str(snaps[j[1]].get("enemy_family", "")).lower() in fset]
    if args.limit > 0:
        jobs = jobs[: args.limit]

    g75_params = dict(load_gen75_anchor())
    ranker = None
    model_str = f"PlanA_CPU ({args.policy_version})"

    if args.arm in ("planb_g82", "planb_g83", "planb_g84", "planb_g85"):
        import headless_bb_rs as _rs
        from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference

        if args.enemy_bc:
            if args.enemy_bc.upper() == "CLEAR":
                _rs.ebc_clear_model()
            elif pathlib.Path(args.enemy_bc).exists():
                print(f"[Eval] Enemy BC loaded: {_rs.ebc_load_model(str(args.enemy_bc))}", flush=True)

        if args.onnx_path and args.head_path:
            ox_p, hd_p = pathlib.Path(args.onnx_path), pathlib.Path(args.head_path)
        elif args.arm == "planb_g82":
            ox_p, hd_p = DATA_DIR / "gen82_afterstate_9m.onnx", DATA_DIR / "gen82_afterstate_head.bin"
        elif args.arm == "planb_g83":
            ox_p, hd_p = DATA_DIR / "gen83_afterstate_9m.onnx", DATA_DIR / "gen83_afterstate_head.bin"
        elif args.arm == "planb_g85":
            ox_p, hd_p = DATA_DIR / "gen85_afterstate.onnx", DATA_DIR / "gen85_afterstate_head.bin"
        else:
            g84_ox = DATA_DIR / "gen84_afterstate_10m.onnx"
            g84_hd = DATA_DIR / "gen84_afterstate_head.bin"
            if g84_ox.exists() and g84_hd.exists():
                ox_p, hd_p = g84_ox, g84_hd
            else:
                ox_p, hd_p = DATA_DIR / "gen83_afterstate_9m.onnx", DATA_DIR / "gen83_afterstate_head.bin"
        assert ox_p.exists() and hd_p.exists(), f"Missing model files: {ox_p} / {hd_p}"
        ranker = Gen79AfterstateInference(
            onnx_path=ox_p,
            head_path=hd_p,
            prefer_trt=not args.no_trt,
        )
        model_str = f"{ox_p.name} (sha256={_sha256_file(ox_p)[:12]}) | {getattr(ranker, 'ort_info', '')}"

    # Resolve Gen 84/85 ablation defaults cleanly (Gen 85 defaults to pure Q_sym + margin=7.6 + K=32)
    is_g84_arm = args.arm == "planb_g84"
    is_g85_arm = args.arm == "planb_g85"
    eff_max_cands = int(args.max_cands) if args.max_cands > 0 else (32 if (is_g84_arm or is_g85_arm) else 24)
    eff_use_u_pve = (not args.no_u_pve) if (args.use_u_pve or is_g84_arm) else False
    eff_pure_plan_b = bool(args.pure_plan_b) if args.pure_plan_b is not None else is_g84_arm
    eff_tie_eps = float(args.tie_eps)
    eff_margin = float(args.atomic_margin)
    eff_leaf_mode = int(args.leaf_mode)
    eff_leaf_blend_w = float(args.leaf_blend_w)
    eff_leaf_horizon = int(args.leaf_horizon)
    eff_dyn_crit = bool(args.dynamic_critical_budget)

    print(
        f"=== [GEN84 CROSS-ORIGIN EVAL] split={args.split} (n={len(jobs)}) | arm={args.arm} | "
        f"budget={args.budget_ms}ms (rs={args.rust_budget_ms}ms, dyn_crit={eff_dyn_crit}, nb={args.n_beliefs}) | "
        f"K={eff_max_cands} | U_pve={eff_use_u_pve} | purePB={eff_pure_plan_b}(tie={eff_tie_eps}, m={eff_margin}) | "
        f"leaf={eff_leaf_mode}(w={eff_leaf_blend_w},H={eff_leaf_horizon}) | {model_str} ===",
        flush=True,
    )

    t_all = time.perf_counter()
    records = []
    all_lats: List[float] = []
    all_sims: List[int] = []
    tot_nodes = 0
    tot_ov = 0
    tot_crit_ext = 0
    tot_fallbacks = 0
    max_depth_all = 0

    for idx, (origin, k, sd) in enumerate(jobs):
        snap = snaps[k]
        t0 = time.perf_counter()
        opp = VanillaReforgedPolicy()
        if args.arm == "plana":
            pol = CrownJewelsAutopilotPolicy(g75_params, policy_version=args.policy_version)
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=args.max_rounds)
            nodes, ov, md, cext, afb = 0, 0, 0, 0, 0
        else:
            from tools.headless_bb.plan_b_policy import (
                DEFAULT_MENTOR_K_MULT,
                PlanBRustGPUISMCTSPolicy,
            )

            pol_kwargs = dict(
                budget_ms=args.budget_ms,
                rust_budget_ms=args.rust_budget_ms,
                n_beliefs=args.n_beliefs,
                atomic_accept_margin=eff_margin,
                pale_accept_margin=eff_margin if is_g84_arm else 7.2,
                mentor_k_mult=DEFAULT_MENTOR_K_MULT,
                leaf_mode=eff_leaf_mode,
                leaf_blend_w=eff_leaf_blend_w,
                leaf_horizon=eff_leaf_horizon,
                puct_max_depth=args.puct_max_depth,
                non_pale_macro_mode=args.non_pale_macro,
                ranker=ranker,
                policy_version=args.policy_version,
            )
            # Pass Gen 84 kwargs only if PlanBRustGPUISMCTSPolicy supports them (safe pre/post Stage 1)
            import inspect

            sig_p = inspect.signature(PlanBRustGPUISMCTSPolicy.__init__).parameters
            if "pure_plan_b_mode" in sig_p:
                pol_kwargs["pure_plan_b_mode"] = eff_pure_plan_b
            if "tie_eps" in sig_p:
                pol_kwargs["tie_eps"] = eff_tie_eps
            if "max_nn_cands" in sig_p:
                pol_kwargs["max_nn_cands"] = eff_max_cands
            if "use_u_pve" in sig_p:
                pol_kwargs["use_u_pve"] = eff_use_u_pve
            if "dynamic_critical_budget" in sig_p:
                pol_kwargs["dynamic_critical_budget"] = eff_dyn_crit
            if "critical_rust_budget_ms" in sig_p:
                pol_kwargs["critical_rust_budget_ms"] = int(args.critical_rust_budget_ms)

            pol = PlanBRustGPUISMCTSPolicy(g75_params, **pol_kwargs)
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=args.max_rounds)
            nodes = int(pol.atomic_search_nodes)
            ov = int(pol.atomic_overrides_taken)
            md = int(pol.max_tree_depth_seen)
            cext = int(getattr(pol, "critical_budget_extensions", 0))
            afb = int(getattr(pol, "atomic_fallbacks", 0))
            all_lats.extend(pol.step_latencies_ms)
            all_sims.extend(pol.sims_per_node)
            tot_nodes += nodes
            tot_ov += ov
            tot_crit_ext += cext
            tot_fallbacks += afb
            max_depth_all = max(max_depth_all, md)

        dt = time.perf_counter() - t0
        records.append(
            {
                "key": k,
                "origin": origin,
                "difficulty": str(snap.get("difficulty", "")),
                "formation": str(snap.get("formation", "")),
                "cluster_id": str(snap.get("cluster_id") or f"{origin}:{snap.get('formation', '')}"),
                "enemy_family": str(snap.get("enemy_family", "")),
                "seed": sd,
                "res": res,
                "wall_sec": round(dt, 2),
                "nodes": nodes,
                "overrides": ov,
                "critical_ext": cext,
                "atomic_fallbacks": afb,
                "max_depth": md,
            }
        )
        if (idx + 1) % 8 == 0 or (idx + 1) == len(jobs):
            wins_so_far = sum(1 for r in records if float(r["res"].get("won", 0.0)) > 0.5)
            orc_so_far = [r for r in records if r["enemy_family"] == "Orcs"]
            orc_w = sum(1 for r in orc_so_far if float(r["res"].get("won", 0.0)) > 0.5)
            print(
                f"  [{idx+1:3d}/{len(jobs)}] W={wins_so_far}/{idx+1} ({100.0*wins_so_far/(idx+1):5.1f}%) | "
                f"Orcs={orc_w}/{len(orc_so_far)} | elapsed={time.perf_counter()-t_all:.1f}s",
                flush=True,
            )

    by_origin: Dict[str, List[dict]] = defaultdict(list)
    by_family: Dict[str, List[dict]] = defaultdict(list)
    transfer_rows: List[dict] = []
    for r in records:
        by_origin[r["origin"]].append(r["res"])
        by_family[r["enemy_family"] or "Unknown"].append(r["res"])
        if "TransferPhalanx" in r["formation"] or "Transfer" in r["formation"]:
            transfer_rows.append(r["res"])

    per_origin_summary = {}
    origin_wrs = []
    tot_wins = 0
    tot_n = len(records)
    for orig in ALL_SIX_ORIGINS:
        rows = by_origin[orig]
        if not rows:
            continue
        st = summarize_results(rows)
        w_cnt = sum(1 for x in rows if float(x.get("won", 0.0)) > 0.5)
        to_cnt = sum(1 for x in rows if int(x.get("timed_out", 0)) > 0)
        lo, hi = wilson_ci_95(w_cnt, len(rows))
        per_origin_summary[orig] = {
            "n": len(rows),
            "wins": w_cnt,
            "win_rate": round(st["win_rate"], 4),
            "wilson_95": [round(lo, 4), round(hi, 4)],
            "core_dead": round(st["core_dead"], 3),
            "timeouts": to_cnt,
            "gate_score": round(undead_gate_score(st), 2),
            "avg_rounds": round(sum(float(x.get("rounds", 0)) for x in rows) / max(1, len(rows)), 2),
        }
        origin_wrs.append(st["win_rate"])
        tot_wins += w_cnt

    per_family_summary = {}
    for fam in list(ENEMY_FAMILY_ORDER) + [f for f in sorted(by_family.keys()) if f not in ENEMY_FAMILY_ORDER]:
        rows = by_family.get(fam, [])
        if not rows:
            continue
        st = summarize_results(rows)
        w_cnt = sum(1 for x in rows if float(x.get("won", 0.0)) > 0.5)
        to_cnt = sum(1 for x in rows if int(x.get("timed_out", 0)) > 0)
        lo, hi = wilson_ci_95(w_cnt, len(rows))
        per_family_summary[fam] = {
            "n": len(rows),
            "wins": w_cnt,
            "win_rate": round(st["win_rate"], 4),
            "wilson_95": [round(lo, 4), round(hi, 4)],
            "core_dead": round(st["core_dead"], 3),
            "timeouts": to_cnt,
            "avg_rounds": round(sum(float(x.get("rounds", 0)) for x in rows) / max(1, len(rows)), 2),
        }

    eq_mean_wr = sum(origin_wrs) / max(1, len(origin_wrs))
    weakest_orig = min(per_origin_summary.keys(), key=lambda o: per_origin_summary[o]["win_rate"])
    ov_lo, ov_hi = wilson_ci_95(tot_wins, tot_n)
    boot_lo, boot_hi = stratified_cluster_bootstrap_ci_95(records)
    all_st = summarize_results([r["res"] for r in records])
    lat_st = summarize_latencies(all_lats, all_sims)
    ov_rate = tot_ov / max(1, tot_nodes)
    crit_rate = tot_crit_ext / max(1, tot_nodes)
    fb_rate = tot_fallbacks / max(1, tot_nodes)

    print(f"\n=== [{args.split.upper()} SUMMARY: {args.arm} ({args.label or args.arm})] ===")
    print(
        f"  Win Rate: {100.0*tot_wins/max(1,tot_n):.2f}% ({tot_wins}/{tot_n}) | "
        f"Equal-Weighted 6-Origin: {eq_mean_wr*100:.2f}%"
    )
    print(
        f"  95% Wilson CI: [{ov_lo*100:.2f}%, {ov_hi*100:.2f}%] | "
        f"95% Stratified Cluster-Bootstrap CI: [{boot_lo*100:.2f}%, {boot_hi*100:.2f}%]"
    )
    print(
        f"  Weakest Origin: {weakest_orig} ({per_origin_summary[weakest_orig]['win_rate']*100:.2f}%) | "
        f"Overall CoreDead={all_st['core_dead']:.3f} | Timeouts={sum(v['timeouts'] for v in per_origin_summary.values())} | "
        f"MaxTreeDepth={max_depth_all}"
    )
    print("  Per-Origin:")
    for orig in ALL_SIX_ORIGINS:
        if orig not in per_origin_summary:
            continue
        po = per_origin_summary[orig]
        print(
            f"    {orig:<15} (n={po['n']:2d}): Win={po['win_rate']*100:5.1f}% ({po['wins']:2d}/{po['n']:2d}) "
            f"CI=[{po['wilson_95'][0]*100:4.1f}%,{po['wilson_95'][1]*100:5.1f}%] | CD={po['core_dead']:.2f} | TO={po['timeouts']} | AvgR={po['avg_rounds']:.1f}"
        )
    print("  Per-Enemy-Family:")
    for fam, pf in per_family_summary.items():
        print(
            f"    {fam:<10} (n={pf['n']:3d}): Win={pf['win_rate']*100:5.1f}% ({pf['wins']:3d}/{pf['n']:3d}) "
            f"CI=[{pf['wilson_95'][0]*100:4.1f}%,{pf['wilson_95'][1]*100:5.1f}%] | CD={pf['core_dead']:.2f} | TO={pf['timeouts']} | AvgR={pf['avg_rounds']:.1f}"
        )
    if transfer_rows:
        tr_w = sum(1 for x in transfer_rows if float(x.get("won", 0.0)) > 0.5)
        print(f"  Held-Out Transfer Formation (n={len(transfer_rows)}): Win={100.0*tr_w/len(transfer_rows):.1f}% ({tr_w}/{len(transfer_rows)})")
    print(
        f"  Telemetry: {lat_st} | search_nodes={tot_nodes} overrides={tot_ov} ({ov_rate*100:.1f}%) "
        f"| crit_ext={tot_crit_ext} ({crit_rate*100:.1f}%) | fallbacks={tot_fallbacks} ({fb_rate*100:.2f}%) | wall={time.perf_counter()-t_all:.1f}s"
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
        ref_map = {r["key"]: r for r in ref_d.get("records", [])}
        l2w, w2l, same_w, same_l = 0, 0, 0, 0
        orc_l2w, orc_w2l = 0, 0
        ud_l2w, ud_w2l = 0, 0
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
        print(f"  Paired vs [{paired_cmp['ref_label']}]: {paired_cmp}")

    out_bundle = {
        "label": args.label or args.arm,
        "split": args.split,
        "arm": args.arm,
        "budget_ms": args.budget_ms,
        "rust_budget_ms": args.rust_budget_ms,
        "dynamic_critical_budget": eff_dyn_crit,
        "critical_rust_budget_ms": int(args.critical_rust_budget_ms),
        "n_beliefs": args.n_beliefs,
        "max_cands": eff_max_cands,
        "use_u_pve": eff_use_u_pve,
        "pure_plan_b_mode": eff_pure_plan_b,
        "tie_eps": eff_tie_eps,
        "atomic_margin": eff_margin,
        "leaf_mode": eff_leaf_mode,
        "leaf_blend_w": eff_leaf_blend_w,
        "leaf_horizon": eff_leaf_horizon,
        "non_pale_macro": args.non_pale_macro,
        "policy_version": args.policy_version,
        "model": model_str,
        "equal_weighted_win_rate": round(eq_mean_wr, 4),
        "overall_wins": tot_wins,
        "overall_n": tot_n,
        "overall_wilson_95": [round(ov_lo, 4), round(ov_hi, 4)],
        "overall_cluster_bootstrap_95": [round(boot_lo, 4), round(boot_hi, 4)],
        "weakest_origin": weakest_orig,
        "weakest_origin_win_rate": per_origin_summary[weakest_orig]["win_rate"],
        "overall_core_dead": round(all_st["core_dead"], 4),
        "total_timeouts": sum(v["timeouts"] for v in per_origin_summary.values()),
        "max_tree_depth": max_depth_all,
        "override_rate": round(ov_rate, 4),
        "critical_ext_rate": round(crit_rate, 4),
        "atomic_fallbacks": tot_fallbacks,
        "atomic_fallback_rate": round(fb_rate, 5),
        "per_origin": per_origin_summary,
        "per_family": per_family_summary,
        "telemetry": lat_st,
        "paired_comparison": paired_cmp,
        "records": records,
    }
    if args.out_json:
        out_p = pathlib.Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(out_bundle, indent=2), encoding="utf-8")
        print(f"Saved results to {out_p}", flush=True)
    return out_bundle


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=list(SPLIT_FILES.keys()), default="dev96")
    ap.add_argument("--arm", choices=["plana", "planb_g82", "planb_g83", "planb_g84", "planb_g85"], required=True)
    ap.add_argument("--label", default="")
    ap.add_argument("--budget-ms", type=int, default=485)
    ap.add_argument("--rust-budget-ms", type=int, default=435)
    ap.add_argument("--dynamic-critical-budget", action="store_true")
    ap.add_argument("--critical-rust-budget-ms", type=int, default=720)
    ap.add_argument("--n-beliefs", type=int, default=16)
    ap.add_argument("--puct-max-depth", type=int, default=8)
    ap.add_argument("--max-rounds", type=int, default=32)
    ap.add_argument("--max-cands", type=int, default=0, help="0 = auto (24 for g83, 32 for g84)")
    ap.add_argument("--use-u-pve", action="store_true")
    ap.add_argument("--no-u-pve", action="store_true")
    ap.add_argument("--pure-plan-b", dest="pure_plan_b", action="store_true", default=None)
    ap.add_argument("--no-pure-plan-b", dest="pure_plan_b", action="store_false")
    ap.add_argument("--tie-eps", type=float, default=0.35)
    ap.add_argument("--atomic-margin", type=float, default=7.6)
    ap.add_argument("--leaf-mode", type=int, default=4)
    ap.add_argument("--leaf-blend-w", type=float, default=0.25)
    ap.add_argument("--leaf-horizon", type=int, default=5)
    ap.add_argument("--non-pale-macro", default="auto")
    ap.add_argument("--policy-version", default="auto")
    ap.add_argument("--onnx-path", default="")
    ap.add_argument("--head-path", default="")
    ap.add_argument("--enemy-bc", default="", help="Optional path to enemy_bc_v1.bin (or CLEAR)")
    ap.add_argument("--no-trt", action="store_true")
    ap.add_argument("--family-filter", default="")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--compare-json", default="")
    ap.add_argument("--out-json", default="")
    args = ap.parse_args()
    run_eval(args)


if __name__ == "__main__":
    main()
