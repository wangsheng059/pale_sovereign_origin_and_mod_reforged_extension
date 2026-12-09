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
from tools.headless_bb.bench_cross_origin_gen84 import (
    DATA_DIR,
    ENEMY_FAMILY_ORDER,
    SPLIT_FILES,
    _sha256_file,
    stratified_cluster_bootstrap_ci_95,
    summarize_latencies,
    wilson_ci_95,
)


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
    if args.family_filter:
        fset = {x.strip().lower() for x in args.family_filter.split(",") if x.strip()}
        jobs = [j for j in jobs if str(snaps[j[1]].get("enemy_family", "")).lower() in fset]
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
        def_ebc = DATA_DIR / "enemy_bc_v1.bin"
        assert def_ebc.exists(), f"Missing default Enemy BC model: {def_ebc}"
        ok = rs.ebc_load_model(str(def_ebc))
        assert ok, f"Failed to load default Enemy BC model: {def_ebc}"
        ebc_tag = f"{def_ebc.name} ({_sha256_file(def_ebc)[:12]})"
    else:
        rs.ebc_clear_model()
        ebc_tag = "none(handwritten)"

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

    rs_cfg = {
        "arm": "planb" if is_planb else "plana",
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
    }
    rs_cfg_json = json.dumps(rs_cfg, separators=(",", ":"))

    mode_tag = (
        f"FAST(rs={args.rust_budget_ms}ms,max_sims={args.max_sims})"
        if (args.max_sims > 0 or args.rust_budget_ms < 400)
        else f"FORMAL_SERIAL_GPU(rs={args.rust_budget_ms}ms)"
    )
    print(
        f"=== [GEN85 PURE-RUST CROSS-ORIGIN EVAL] split={args.split} (n={len(jobs)}) | arm={args.arm} | "
        f"{mode_tag} | enemy={args.enemy_regime} ({ebc_tag}) | K={eff_max_cands} | U_pve={eff_use_u_pve} | "
        f"purePB={eff_pure_pb}(m={args.atomic_margin}/{args.pale_margin}) | leaf={args.leaf_mode}(w={args.leaf_blend_w},H={args.leaf_horizon}) | "
        f"{model_str} ===",
        flush=True,
    )

    t_all = time.perf_counter()
    records: List[dict] = []
    all_lats: List[float] = []
    all_sims: List[int] = []
    tot_nodes = 0
    tot_ov = 0
    tot_crit_ext = 0
    tot_fallbacks = 0
    tot_macro_sw = 0
    tot_2nd = 0
    max_depth_all = 0

    for idx, (origin, k, sd) in enumerate(jobs):
        snap = snaps[k]
        snap_str = json.dumps(snap, separators=(",", ":"))
        t0 = time.perf_counter()
        raw = json.loads(rs.eval_battle_full_rs(snap_str, int(sd), rs_cfg_json))
        dt = time.perf_counter() - t0

        lats = [float(x) for x in raw.pop("latencies_ms", [])]
        sims = [int(x) for x in raw.pop("sims_per_node", [])]
        nodes = int(raw.pop("nodes", 0))
        ov = int(raw.pop("overrides", 0))
        cext = int(raw.pop("critical_ext", 0))
        afb = int(raw.pop("atomic_fallbacks", 0))
        msw = int(raw.pop("macro_switches", 0))
        s2 = int(raw.pop("second_action_searches", 0))
        md = int(raw.pop("max_depth", 0))
        _ws = float(raw.pop("wall_sec", dt))

        all_lats.extend(lats)
        all_sims.extend(sims)
        tot_nodes += nodes
        tot_ov += ov
        tot_crit_ext += cext
        tot_fallbacks += afb
        tot_macro_sw += msw
        tot_2nd += s2
        max_depth_all = max(max_depth_all, md)

        records.append(
            {
                "key": k,
                "origin": origin,
                "difficulty": str(snap.get("difficulty", "")),
                "formation": str(snap.get("formation", "")),
                "cluster_id": str(snap.get("cluster_id") or f"{origin}:{snap.get('formation', '')}"),
                "enemy_family": str(snap.get("enemy_family", "")),
                "seed": sd,
                "res": raw,
                "wall_sec": round(dt, 3),
                "nodes": nodes,
                "overrides": ov,
                "macro_switches": msw,
                "second_action_searches": s2,
                "critical_ext": cext,
                "atomic_fallbacks": afb,
                "max_depth": md,
            }
        )

        if (idx + 1) % 8 == 0 or (idx + 1) == len(jobs):
            cur_w = sum(1 for r in records if float(r["res"].get("won", 0.0)) > 0.5)
            orc_r = [r for r in records if r["enemy_family"] == "Orcs"]
            orc_w = sum(1 for r in orc_r if float(r["res"].get("won", 0.0)) > 0.5)
            cur_cd = sum(float(r["res"].get("core_dead", 0.0)) for r in records) / max(1, len(records))
            print(
                f"  [{idx+1:3d}/{len(jobs)}] W={cur_w}/{idx+1} ({cur_w/(idx+1)*100:5.1f}%) | "
                f"CD={cur_cd:.2f} | Orcs={orc_w}/{len(orc_r)} | elapsed={time.perf_counter()-t_all:.1f}s",
                flush=True,
            )

    per_origin_summary: Dict[str, dict] = {}
    for orig in ALL_SIX_ORIGINS:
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
    crit_rate = tot_crit_ext / max(1, tot_nodes)
    fb_rate = tot_fallbacks / max(1, tot_ov)

    print("\n" + "=" * 92)
    print(f"PURE-RUST CROSS-ORIGIN SUMMARY [{args.label or args.arm}] split={args.split} enemy={args.enemy_regime}")
    print("=" * 92)
    for orig in ALL_SIX_ORIGINS:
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
        f"  Telemetry: nodes={lat_st['nodes']} P50={lat_st['p50_ms']:.1f}ms P95={lat_st['p95_ms']:.1f}ms "
        f"P99={lat_st['p99_ms']:.1f}ms Max={lat_st['max_ms']:.1f}ms AvgSims={lat_st['avg_sims']:.1f} | "
        f"Override={ov_rate*100:.1f}% CritExt={crit_rate*100:.1f}% Fallback={tot_fallbacks} ({fb_rate*100:.2f}%) | "
        f"Wall={time.perf_counter()-t_all:.1f}s"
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
    if args.out_json:
        out_p = pathlib.Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(out_bundle, indent=2), encoding="utf-8")
        print(f"Saved results to {out_p}", flush=True)
    return out_bundle


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=list(SPLIT_FILES.keys()), default="dev96_g85")
    ap.add_argument("--arm", choices=["plana", "planb_g83", "planb_g84", "planb_g85"], required=True)
    ap.add_argument("--label", default="")
    ap.add_argument("--rust-budget-ms", type=int, default=435)
    ap.add_argument("--max-sims", type=int, default=0, help="0 = wall-clock mode; >0 = fast fixed-sim diagnostic cap")
    ap.add_argument("--dynamic-critical-budget", action="store_true")
    ap.add_argument("--critical-rust-budget-ms", type=int, default=720)
    ap.add_argument("--n-beliefs", type=int, default=16)
    ap.add_argument("--puct-max-depth", type=int, default=0, help="0 = auto (8 if budget>=220 else 6)")
    ap.add_argument("--max-rounds", type=int, default=32)
    ap.add_argument("--max-cands", type=int, default=0, help="0 = auto (24 for g83, 32 for g84/g85)")
    ap.add_argument("--use-u-pve", action="store_true")
    ap.add_argument("--no-u-pve", action="store_true")
    ap.add_argument("--pure-plan-b", action="store_true")
    ap.add_argument("--tie-eps", type=float, default=0.35)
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
    ap.add_argument("--onnx-path", default="")
    ap.add_argument("--head-path", default="")
    ap.add_argument("--no-trt", action="store_true")
    ap.add_argument("--family-filter", default="")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--compare-json", default="")
    ap.add_argument("--out-json", default="")
    args = ap.parse_args()
    run_eval_rs(args)


if __name__ == "__main__":
    main()
