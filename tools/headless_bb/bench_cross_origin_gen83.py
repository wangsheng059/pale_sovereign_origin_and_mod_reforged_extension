#!/usr/bin/env python3
"""Gen 83 Cross-Origin PvE & 3-Way Attribution Benchmark Runner.

Evaluates 6 target origins (`Mercenaries`, `PeasantMilitia`, `Gladiators`, `LoneWolf`,
`DavkulCultists`, `PaleSovereign`) on identical CRN seeds and reports:
  - Equal-weighted overall win rate across the 6 origins + 95% Wilson CI,
  - Per-origin win rate, core deaths, timeouts, and weakest-origin win rate,
  - Held-out Transfer Formation win rate (when present in `blind300`),
  - Latency P50 / P95 / P99 / Max, AvgSims/node, and overrides taken,
  - Paired battle-by-battle comparison (`L->W`, `W->L`, paired win-rate delta, core-death delta)
    against any saved reference JSON (`--compare-json`).
"""
from __future__ import annotations

import argparse
import json
import math
import os
import pathlib
import sys
import time
import zlib
from collections import defaultdict
from typing import Dict, List, Optional, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.build_cross_origin_gen83 import ALL_SIX_ORIGINS
from tools.headless_bb.cli_bench import load_gen75_anchor, summarize_results, undead_gate_score
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.policies.params import GEN82_POLICY_VERSION, GEN83_POLICY_VERSION

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def wilson_ci_95(wins: int, n: int) -> Tuple[float, float]:
    if n <= 0:
        return 0.0, 0.0
    z = 1.959963984540054
    phat = wins / n
    denom = 1.0 + (z * z) / n
    center = (phat + (z * z) / (2.0 * n)) / denom
    half = (z * math.sqrt((phat * (1.0 - phat) + (z * z) / (4.0 * n)) / n)) / denom
    return max(0.0, center - half), min(1.0, center + half)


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


def load_cross_origin_split(split: str) -> Tuple[Dict[str, dict], List[Tuple[str, str, int]]]:
    fname = (
        "snapshots_dev_cross_origin_gen83.json"
        if split == "dev"
        else "snapshots_blind_cross_origin_gen83.json"
    )
    p = DATA_DIR / fname
    assert p.exists(), f"Missing snapshot bundle: {p}"
    d = json.loads(p.read_text("utf-8"))
    assert int(d.get("prior_overlap_md5_count", -1)) == 0, f"MD5 overlap != 0 in {p}!"
    snaps = d["snapshots"]
    jobs = []
    for k in sorted(snaps.keys()):
        origin = str(snaps[k]["origin"])
        sd = (zlib.crc32(f"g83_eval:{split}:{k}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append((origin, k, sd))
    return snaps, jobs


def run_eval(args) -> dict:
    if args.arm == "planb_g82":
        os.environ["BB_FORCE_GEN82"] = "1"
        eff_macro = "off" if args.non_pale_macro == "auto" else args.non_pale_macro
        eff_pol_ver = GEN82_POLICY_VERSION if args.policy_version == "auto" else args.policy_version
    elif args.arm == "planb_g83":
        os.environ.pop("BB_FORCE_GEN82", None)
        eff_macro = "strict_lcb" if args.non_pale_macro == "auto" else args.non_pale_macro
        eff_pol_ver = GEN83_POLICY_VERSION if args.policy_version == "auto" else args.policy_version
    else:
        eff_macro = "off" if args.non_pale_macro == "auto" else args.non_pale_macro
        eff_pol_ver = GEN82_POLICY_VERSION if args.policy_version == "auto" else args.policy_version
    args.non_pale_macro = eff_macro
    args.policy_version = eff_pol_ver

    snaps, jobs = load_cross_origin_split(args.split)
    g75_params = dict(load_gen75_anchor())
    tac_raw = str(getattr(args, "g83_tac", "") or "").strip().lower()
    if args.policy_version == GEN83_POLICY_VERSION and not tac_raw:
        tac_raw = "all"
    if tac_raw and tac_raw != "none":
        toks = {t.strip() for t in tac_raw.split(",") if t.strip()}
        if "all" in toks or "cracked" in toks:
            g75_params["g83_cracked_focus"] = 1.0
        if "all" in toks or "cover" in toks:
            g75_params["g83_squad_cover"] = 1.0
        if "all" in toks or "endgame" in toks:
            g75_params["g83_endgame_chase"] = 1.0

    ranker = None
    model_str = f"PlanA_CPU ({args.policy_version})"
    if args.arm in ("planb_g82", "planb_g83"):
        from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference
        from tools.headless_bb.plan_b_policy import (
            DEFAULT_ATOMIC_ACCEPT_MARGIN,
            DEFAULT_LEAF_BLEND_W,
            DEFAULT_LEAF_HORIZON,
            DEFAULT_LEAF_MODE,
            DEFAULT_MENTOR_K_MULT,
            DEFAULT_PALE_ACCEPT_MARGIN,
            get_shared_ranker,
        )

        if args.onnx_path and args.head_path:
            ranker = Gen79AfterstateInference(
                onnx_path=pathlib.Path(args.onnx_path),
                head_path=pathlib.Path(args.head_path),
                prefer_trt=not args.no_trt,
            )
        elif args.arm == "planb_g82":
            ranker = Gen79AfterstateInference(
                onnx_path=DATA_DIR / "gen82_afterstate_9m.onnx",
                head_path=DATA_DIR / "gen82_afterstate_head.bin",
                prefer_trt=not args.no_trt,
            )
        else:
            g83_onnx = DATA_DIR / "gen83_afterstate_9m.onnx"
            g83_head = DATA_DIR / "gen83_afterstate_head.bin"
            assert g83_onnx.exists() and g83_head.exists(), "Missing gen83_afterstate_9m.{onnx,bin}!"
            ranker = Gen79AfterstateInference(
                onnx_path=g83_onnx,
                head_path=g83_head,
                prefer_trt=not args.no_trt,
            )
        model_str = f"{getattr(ranker, 'onnx_path', '')} | {getattr(ranker, 'ort_info', '')}"

    print(
        f"=== [GEN83 CROSS-ORIGIN EVAL] split={args.split} (n={len(jobs)}) | arm={args.arm} | "
        f"budget={args.budget_ms}ms (rs={args.rust_budget_ms}ms, nb={args.n_beliefs}) | "
        f"non_pale_macro={args.non_pale_macro} | pol_ver={args.policy_version} | g83_tac={tac_raw or 'none'} | {model_str} ===",
        flush=True,
    )

    t_all = time.perf_counter()
    records = []
    all_lats: List[float] = []
    all_sims: List[int] = []
    tot_nodes = 0
    tot_ov = 0
    max_depth_all = 0

    for idx, (origin, k, sd) in enumerate(jobs):
        snap = snaps[k]
        t0 = time.perf_counter()
        opp = VanillaReforgedPolicy()
        if args.arm == "plana":
            pol = CrownJewelsAutopilotPolicy(g75_params, policy_version=args.policy_version)
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=args.max_rounds)
            nodes, ov, md = 0, 0, 0
        else:
            from tools.headless_bb.plan_b_policy import (
                DEFAULT_ATOMIC_ACCEPT_MARGIN,
                DEFAULT_LEAF_BLEND_W,
                DEFAULT_LEAF_HORIZON,
                DEFAULT_LEAF_MODE,
                DEFAULT_MENTOR_K_MULT,
                DEFAULT_PALE_ACCEPT_MARGIN,
                PlanBRustGPUISMCTSPolicy,
            )

            pol = PlanBRustGPUISMCTSPolicy(
                g75_params,
                budget_ms=args.budget_ms,
                rust_budget_ms=args.rust_budget_ms,
                n_beliefs=args.n_beliefs,
                atomic_accept_margin=DEFAULT_ATOMIC_ACCEPT_MARGIN,
                pale_accept_margin=DEFAULT_PALE_ACCEPT_MARGIN,
                mentor_k_mult=DEFAULT_MENTOR_K_MULT,
                leaf_mode=DEFAULT_LEAF_MODE,
                leaf_blend_w=DEFAULT_LEAF_BLEND_W,
                leaf_horizon=DEFAULT_LEAF_HORIZON,
                puct_max_depth=args.puct_max_depth,
                non_pale_macro_mode=args.non_pale_macro,
                ranker=ranker,
                policy_version=args.policy_version,
            )
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=args.max_rounds)
            nodes = int(pol.atomic_search_nodes)
            ov = int(pol.atomic_overrides_taken)
            md = int(pol.max_tree_depth_seen)
            all_lats.extend(pol.step_latencies_ms)
            all_sims.extend(pol.sims_per_node)
            tot_nodes += nodes
            tot_ov += ov
            max_depth_all = max(max_depth_all, md)

        dt = time.perf_counter() - t0
        records.append(
            {
                "key": k,
                "origin": origin,
                "difficulty": str(snap.get("difficulty", "")),
                "formation": str(snap.get("formation", "")),
                "enemy_family": str(snap.get("enemy_family", "")),
                "seed": sd,
                "res": res,
                "wall_sec": round(dt, 2),
                "nodes": nodes,
                "overrides": ov,
                "max_depth": md,
            }
        )
        if (idx + 1) % 6 == 0 or (idx + 1) == len(jobs):
            wins_so_far = sum(1 for r in records if float(r["res"].get("won", 0.0)) > 0.5)
            print(
                f"  [{idx+1:3d}/{len(jobs)}] W={wins_so_far}/{idx+1} ({100.0*wins_so_far/(idx+1):5.1f}%) | "
                f"elapsed={time.perf_counter()-t_all:.1f}s",
                flush=True,
            )

    by_origin: Dict[str, List[dict]] = defaultdict(list)
    transfer_rows: List[dict] = []
    for r in records:
        by_origin[r["origin"]].append(r["res"])
        if "TransferPhalanx" in r["formation"]:
            transfer_rows.append(r["res"])

    per_origin_summary = {}
    origin_wrs = []
    tot_wins = 0
    tot_n = len(records)
    for orig in ALL_SIX_ORIGINS:
        rows = by_origin[orig]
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

    eq_mean_wr = sum(origin_wrs) / max(1, len(origin_wrs))
    weakest_orig = min(ALL_SIX_ORIGINS, key=lambda o: per_origin_summary[o]["win_rate"])
    ov_lo, ov_hi = wilson_ci_95(tot_wins, tot_n)
    all_st = summarize_results([r["res"] for r in records])
    lat_st = summarize_latencies(all_lats, all_sims)

    print(f"\n=== [{args.split.upper()} SUMMARY: {args.arm} ({args.label or args.arm})] ===")
    print(
        f"  Equal-Weighted 6-Origin Win Rate: {eq_mean_wr*100:.2f}% ({tot_wins}/{tot_n}, 95% Wilson [{ov_lo*100:.2f}%, {ov_hi*100:.2f}%])"
    )
    print(
        f"  Weakest Origin: {weakest_orig} ({per_origin_summary[weakest_orig]['win_rate']*100:.2f}%) | "
        f"Overall CoreDead={all_st['core_dead']:.3f} | Timeouts={sum(v['timeouts'] for v in per_origin_summary.values())} | "
        f"MaxTreeDepth={max_depth_all}"
    )
    for orig in ALL_SIX_ORIGINS:
        po = per_origin_summary[orig]
        print(
            f"    {orig:<15} (n={po['n']:2d}): Win={po['win_rate']*100:5.1f}% ({po['wins']:2d}/{po['n']:2d}) "
            f"CI=[{po['wilson_95'][0]*100:4.1f}%,{po['wilson_95'][1]*100:5.1f}%] | CD={po['core_dead']:.2f} | TO={po['timeouts']} | AvgR={po['avg_rounds']:.1f}"
        )
    if transfer_rows:
        tr_w = sum(1 for x in transfer_rows if float(x.get("won", 0.0)) > 0.5)
        print(f"  Held-Out Transfer Formation (n={len(transfer_rows)}): Win={100.0*tr_w/len(transfer_rows):.1f}% ({tr_w}/{len(transfer_rows)})")
    print(f"  Telemetry: {lat_st} | search_nodes={tot_nodes} overrides={tot_ov} wall={time.perf_counter()-t_all:.1f}s")

    paired_cmp = None
    if args.compare_json and pathlib.Path(args.compare_json).exists():
        ref_d = json.loads(pathlib.Path(args.compare_json).read_text("utf-8"))
        ref_map = {r["key"]: r for r in ref_d.get("records", [])}
        l2w, w2l, same_w, same_l = 0, 0, 0, 0
        cd_diffs = []
        for r in records:
            rr = ref_map.get(r["key"])
            if rr is None:
                continue
            w_new = float(r["res"].get("won", 0.0)) > 0.5
            w_old = float(rr["res"].get("won", 0.0)) > 0.5
            if (not w_old) and w_new:
                l2w += 1
            elif w_old and (not w_new):
                w2l += 1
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
        }
        print(f"  Paired vs [{paired_cmp['ref_label']}]: {paired_cmp}")

    out_bundle = {
        "label": args.label or args.arm,
        "split": args.split,
        "arm": args.arm,
        "budget_ms": args.budget_ms,
        "rust_budget_ms": args.rust_budget_ms,
        "n_beliefs": args.n_beliefs,
        "non_pale_macro": args.non_pale_macro,
        "policy_version": args.policy_version,
        "g83_tac": tac_raw or "none",
        "model": model_str,
        "equal_weighted_win_rate": round(eq_mean_wr, 4),
        "overall_wins": tot_wins,
        "overall_n": tot_n,
        "overall_wilson_95": [round(ov_lo, 4), round(ov_hi, 4)],
        "weakest_origin": weakest_orig,
        "weakest_origin_win_rate": per_origin_summary[weakest_orig]["win_rate"],
        "overall_core_dead": round(all_st["core_dead"], 4),
        "total_timeouts": sum(v["timeouts"] for v in per_origin_summary.values()),
        "max_tree_depth": max_depth_all,
        "per_origin": per_origin_summary,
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
    ap.add_argument("--split", choices=["dev", "blind300"], default="dev")
    ap.add_argument("--arm", choices=["plana", "planb_g82", "planb_g83"], required=True)
    ap.add_argument("--label", default="")
    ap.add_argument("--budget-ms", type=int, default=485)
    ap.add_argument("--rust-budget-ms", type=int, default=465)
    ap.add_argument("--n-beliefs", type=int, default=16)
    ap.add_argument("--puct-max-depth", type=int, default=8)
    ap.add_argument("--max-rounds", type=int, default=32)
    ap.add_argument("--non-pale-macro", default="auto")
    ap.add_argument("--policy-version", default="auto")
    ap.add_argument("--g83-tac", default="", help="Comma-separated Gen 83 Stage 2 tactics: none,cracked,cover,endgame,all")
    ap.add_argument("--onnx-path", default="")
    ap.add_argument("--head-path", default="")
    ap.add_argument("--no-trt", action="store_true")
    ap.add_argument("--compare-json", default="")
    ap.add_argument("--out-json", default="")
    args = ap.parse_args()
    run_eval(args)


if __name__ == "__main__":
    main()
