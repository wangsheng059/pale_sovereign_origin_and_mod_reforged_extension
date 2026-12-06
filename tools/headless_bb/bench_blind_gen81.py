#!/usr/bin/env python3
"""Gen 81 Phase 3: STRICT ONE-SHOT 3-Way Blind81 Benchmark (Plan A Gen 75 vs Plan B Gen 80 4.15M vs Plan B Gen 81 4.15M Value-Leaf).

Each arm runs in its own CLEAN single-GPU (or CPU for Plan A) process:
  1. `python -m tools.headless_bb.bench_blind_gen81 --arm plana --out-json ...`
  2. `$env:BB_FORCE_GEN80="1"; python -m tools.headless_bb.bench_blind_gen81 --arm gen80 --out-json ...`
  3. `$env:BB_FORCE_GEN80="0"; python -m tools.headless_bb.bench_blind_gen81 --arm gen81 --out-json ...`
  4. `python -m tools.headless_bb.bench_blind_gen81 --summarize plana.json gen80.json gen81.json`

Uses STRICTLY FROZEN Layer-1 gate metrics (`cli_bench.py::undead_gate_score` & `mir_gate_score`).
Player 1 TEST 1.sav is permanently retired; Blind81 covers 62 unseen battles (0 MD5 overlap vs all 15 prior blind sets!):
  - 42 real-game snapshots (`snapshots_blind_gen81.json`, seed_base=18101):
      18 B81_Champ_Pale + 18 B81_Scourge_Pale + 6 B81_Mirror (19v19 Noble19 & 20v20 Nomad20)
  - 20 sealed representative Pure-Living + Peasant16 + GladElite12 + Beasts (`snapshots_blind_gen81_living.json`, seeds=18101/18202):
      8 MidLate12 + 4 Peasant16 + 4 GladElite12 + 4 EarlyMid9 (incl. 4 Beasts battles)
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
from typing import Dict, List, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.cli_bench import (
    load_gen75_anchor,
    mir_gate_score,
    summarize_results,
    undead_gate_score,
)
from tools.headless_bb.engine import HeadlessBattle

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def load_blind81_bundle() -> Tuple[Dict[str, dict], List[Tuple[str, str, int, bool]]]:
    """Return (snaps_by_key, jobs=[(track, key, seed, is_mirror), ...]) for all 62 Blind81 battles."""
    p_main = DATA_DIR / "snapshots_blind_gen81.json"
    p_liv = DATA_DIR / "snapshots_blind_gen81_living.json"
    assert p_main.exists(), f"Missing sealed Blind81 main bundle: {p_main}"
    assert p_liv.exists(), f"Missing sealed Blind81 living bundle: {p_liv}"

    d_main = json.loads(p_main.read_text("utf-8"))
    d_liv = json.loads(p_liv.read_text("utf-8"))
    assert d_main.get("prior_overlap_md5_count", -1) == 0, "Blind81 main overlap != 0!"
    assert d_liv.get("prior_overlap_md5_count", -1) == 0, "Blind81 living overlap != 0!"

    snaps: Dict[str, dict] = {}
    jobs: List[Tuple[str, str, int, bool]] = []

    for k in sorted(d_main["snapshots"].keys()):
        sn = d_main["snapshots"][k]
        kd = str(sn.get("kind", ""))
        is_mir = (kd == "mirror") or k.startswith("mirror_")
        if is_mir:
            trk = "B81_Mirror"
        elif kd == "champ" or k.startswith("champ_"):
            trk = "B81_Champ_Pale"
        else:
            trk = "B81_Scourge_Pale"
        pk = f"main::{k}"
        snaps[pk] = sn
        sd = (zlib.crc32(f"blind81:{pk}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append((trk, pk, sd, is_mir))

    for k in sorted(d_liv["snapshots"].keys()):
        sn = d_liv["snapshots"][k]
        tier = str(sn.get("track_b_tier", "LivingB_MidLate12"))
        if "Peasant" in tier:
            trk = "B81_Living_Peasant16"
        elif "Glad" in tier:
            trk = "B81_Living_GladElite12"
        elif "EarlyMid" in tier:
            trk = "B81_Living_EarlyMid9"
        else:
            trk = "B81_Living_MidLate12"
        pk = f"liv::{k}"
        snaps[pk] = sn
        sd = (zlib.crc32(f"blind81:{pk}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append((trk, pk, sd, False))

    return snaps, jobs


def _summarize_latency(lats: List[float], sims: List[int]) -> dict:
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


def run_arm(arm: str, budget_ms: int, rust_budget_ms: int, n_beliefs: int, out_json: pathlib.Path) -> dict:
    snaps, jobs = load_blind81_bundle()
    g75_params = load_gen75_anchor()

    ranker = None
    model_str = "PlanA_Gen75_CPU"
    atomic_margin = 0.0
    pale_margin = 0.0
    mentor_k_mult = 1.8
    leaf_mode = 0
    leaf_blend_w = 0.0
    leaf_horizon = 6

    if arm in ("gen80", "gen81"):
        from tools.headless_bb.plan_b_policy import (
            DEFAULT_ATOMIC_ACCEPT_MARGIN,
            DEFAULT_LEAF_BLEND_W,
            DEFAULT_LEAF_HORIZON,
            DEFAULT_LEAF_MODE,
            DEFAULT_MENTOR_K_MULT,
            DEFAULT_PALE_ACCEPT_MARGIN,
            get_shared_ranker,
        )

        if arm == "gen80":
            # Exact frozen Gen 80 shipped configuration (leaf_mode=0, 8.5/11.5, mK=1.8, gen80_afterstate_4m)
            os.environ["BB_FORCE_GEN80"] = "1"
            os.environ["BB_FORCE_GEN79"] = "0"
            ranker = get_shared_ranker(force_gen80=True)
            assert ranker is not None and "gen80_afterstate_4m" in str(getattr(ranker, "onnx_path", "")), (
                f"Expected gen80_afterstate_4m ranker, got {getattr(ranker, 'onnx_path', None)}"
            )
            atomic_margin = 8.5
            pale_margin = 11.5
            mentor_k_mult = 1.8
            leaf_mode = 0
            leaf_blend_w = 0.0
            leaf_horizon = 6
        else:
            os.environ["BB_FORCE_GEN80"] = "0"
            os.environ["BB_FORCE_GEN79"] = "0"
            ranker = get_shared_ranker(force_gen79=False, force_gen80=False)
            assert ranker is not None and "gen81_afterstate_4m" in str(getattr(ranker, "onnx_path", "")), (
                f"Expected gen81_afterstate_4m ranker, got {getattr(ranker, 'onnx_path', None)}"
            )
            atomic_margin = DEFAULT_ATOMIC_ACCEPT_MARGIN
            pale_margin = DEFAULT_PALE_ACCEPT_MARGIN
            mentor_k_mult = DEFAULT_MENTOR_K_MULT
            leaf_mode = DEFAULT_LEAF_MODE
            leaf_blend_w = DEFAULT_LEAF_BLEND_W
            leaf_horizon = DEFAULT_LEAF_HORIZON
        model_str = f"{getattr(ranker, 'onnx_path', '')} | {getattr(ranker, 'ort_info', '')}"

    print(
        f"=== [BLIND81 ONE-SHOT] arm={arm} | n={len(jobs)} | budget={budget_ms}ms (rs={rust_budget_ms}ms) "
        f"nb={n_beliefs} lm={leaf_mode} H={leaf_horizon} w={leaf_blend_w} margins=({atomic_margin}/{pale_margin}) mK={mentor_k_mult} | {model_str} ===",
        flush=True,
    )
    t_start = time.perf_counter()
    results = []
    all_lat: List[float] = []
    all_sims: List[int] = []
    tot_ov = 0
    tot_nodes = 0
    tot_max_d = 0

    for idx, (trk, pk, sd, is_mir) in enumerate(jobs):
        snap = snaps[pk]
        t0 = time.perf_counter()
        opp = CrownJewelsAutopilotPolicy(g75_params) if is_mir else VanillaReforgedPolicy()
        max_r = 40 if is_mir else 32
        if arm == "plana":
            pol = CrownJewelsAutopilotPolicy(g75_params)
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=max_r, self_play_mode=is_mir)
            ov = 0
            nodes = 0
            max_d = 0
            b_lat: List[float] = []
            b_sims: List[int] = []
        else:
            from tools.headless_bb.plan_b_policy import PlanBRustGPUISMCTSPolicy

            pol = PlanBRustGPUISMCTSPolicy(
                g75_params,
                budget_ms=budget_ms,
                rust_budget_ms=rust_budget_ms,
                n_beliefs=n_beliefs,
                atomic_accept_margin=atomic_margin,
                pale_accept_margin=pale_margin,
                mentor_k_mult=mentor_k_mult,
                leaf_mode=leaf_mode,
                leaf_blend_w=leaf_blend_w,
                leaf_horizon=leaf_horizon,
                ranker=ranker,
                enemy_aggro_mode=0,
            )
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=max_r, self_play_mode=is_mir)
            ov = int(pol.atomic_overrides_taken)
            nodes = int(pol.search_nodes)
            max_d = int(pol.max_tree_depth_seen)
            b_lat = list(pol.step_latencies_ms)
            b_sims = list(pol.sims_per_node)
            all_lat.extend(b_lat)
            all_sims.extend(b_sims)
            tot_ov += ov
            tot_nodes += nodes
            tot_max_d = max(tot_max_d, max_d)

        dt = time.perf_counter() - t0
        results.append(
            {
                "track": trk,
                "key": pk,
                "seed": sd,
                "is_mirror": is_mir,
                "camp": str(snap.get("camp", "")),
                "res": res,
                "wall_sec": round(dt, 2),
                "nodes": nodes,
                "overrides": ov,
                "max_depth": max_d,
                "telemetry": _summarize_latency(b_lat, b_sims),
            }
        )
        if (idx + 1) % 10 == 0 or (idx + 1) == len(jobs):
            pve_so_far = [r["res"] for r in results if not r["is_mirror"]]
            mir_so_far = [r["res"] for r in results if r["is_mirror"]]
            pw = (sum(r["won"] for r in pve_so_far) / max(1, len(pve_so_far))) * 100.0 if pve_so_far else 0.0
            mw = (sum(r["won"] for r in mir_so_far) / max(1, len(mir_so_far))) * 100.0 if mir_so_far else 0.0
            print(
                f"  ... [{arm}] {idx+1:2d}/{len(jobs)} ({time.perf_counter()-t_start:5.1f}s) | "
                f"PvE_WR={pw:5.2f}% (n={len(pve_so_far)}) | Mir_WR={mw:5.2f}% (n={len(mir_so_far)}) | "
                f"Ov%={100.0*tot_ov/max(1,tot_nodes):.1f}%",
                flush=True,
            )

    tel = _summarize_latency(all_lat, all_sims)
    tel["max_depth"] = tot_max_d
    tel["avg_overrides_per_battle"] = round(tot_ov / max(1, len(results)), 2)
    tel["override_rate_pct"] = round(100.0 * tot_ov / max(1, tot_nodes), 2)
    tel["wall_sec"] = round(time.perf_counter() - t_start, 1)

    payload = {
        "arm": arm,
        "model": model_str,
        "budget_ms": budget_ms,
        "rust_budget_ms": rust_budget_ms,
        "n_beliefs": n_beliefs,
        "leaf_mode": leaf_mode,
        "leaf_horizon": leaf_horizon,
        "leaf_blend_w": leaf_blend_w,
        "atomic_margin": atomic_margin,
        "pale_margin": pale_margin,
        "mentor_k_mult": mentor_k_mult,
        "n_battles": len(results),
        "telemetry": tel,
        "results": results,
    }
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(
        f"DONE [{arm}] wall={tel['wall_sec']}s | P50={tel['p50_ms']}ms P95={tel['p95_ms']}ms "
        f"Max={tel['max_ms']}ms AvgSims={tel['avg_sims']} maxD={tot_max_d} Ov%={tel['override_rate_pct']}% -> {out_json}",
        flush=True,
    )
    return payload


def _paired_stats(base_rows: List[dict], cand_rows: List[dict], is_mirror: bool) -> dict:
    assert len(base_rows) == len(cand_rows)
    n = len(base_rows)
    b_res = [r["res"] for r in base_rows]
    c_res = [r["res"] for r in cand_rows]
    sb = summarize_results(b_res)
    sc = summarize_results(c_res)
    gb = mir_gate_score(sb) if is_mirror else undead_gate_score(sb)
    gc = mir_gate_score(sc) if is_mirror else undead_gate_score(sc)
    w_up = 0
    w_dn = 0
    diffs = []
    for rb, rc in zip(b_res, c_res):
        wb = rb["won"] > 0.5
        wc = rc["won"] > 0.5
        if wc and not wb:
            w_up += 1
        elif wb and not wc:
            w_dn += 1
        sb_i = mir_gate_score(summarize_results([rb])) if is_mirror else undead_gate_score(summarize_results([rb]))
        sc_i = mir_gate_score(summarize_results([rc])) if is_mirror else undead_gate_score(summarize_results([rc]))
        diffs.append(sc_i - sb_i)
    mc_z = (w_up - w_dn) / math.sqrt(w_up + w_dn) if (w_up + w_dn) > 0 else 0.0
    mean_d = sum(diffs) / max(1, n)
    var_d = sum((x - mean_d) ** 2 for x in diffs) / max(1, n - 1) if n > 1 else 0.0
    t_stat = mean_d / math.sqrt(var_d / n) if (n > 1 and var_d > 1e-12) else 0.0
    ov_c = sum(r.get("overrides", 0) for r in cand_rows) / max(1, n)
    return {
        "n": n,
        "base_wr": sb["win_rate"] * 100.0,
        "cand_wr": sc["win_rate"] * 100.0,
        "base_gate": gb,
        "cand_gate": gc,
        "d_gate": gc - gb,
        "base_cd": sb["core_dead"],
        "cand_cd": sc["core_dead"],
        "base_chief": sb.get("chief_surv", sb.get("chief_alive", 0.0)) * 100.0,
        "cand_chief": sc.get("chief_surv", sc.get("chief_alive", 0.0)) * 100.0,
        "flips": f"+{w_up}/-{w_dn}",
        "mcnemar_z": mc_z,
        "paired_t": t_stat,
        "ov_per_battle": ov_c,
    }


def summarize_three_way(p_plana: pathlib.Path, p_g80: pathlib.Path, p_g81: pathlib.Path, out_json: pathlib.Path | None = None):
    da = json.loads(p_plana.read_text("utf-8"))
    d80 = json.loads(p_g80.read_text("utf-8"))
    d81 = json.loads(p_g81.read_text("utf-8"))

    ra = {r["key"]: r for r in da["results"]}
    r80 = {r["key"]: r for r in d80["results"]}
    r81 = {r["key"]: r for r in d81["results"]}
    keys = sorted(ra.keys())
    assert set(keys) == set(r80.keys()) == set(r81.keys()), "Key mismatch across 3 arms!"

    slices = [
        ("B81_Champ_Pale", lambda r: r["track"] == "B81_Champ_Pale", False),
        ("B81_Scourge_Pale", lambda r: r["track"] == "B81_Scourge_Pale", False),
        ("B81_Pale_All36", lambda r: r["track"] in ("B81_Champ_Pale", "B81_Scourge_Pale"), False),
        ("B81_Living_MidLate12", lambda r: r["track"] == "B81_Living_MidLate12", False),
        ("B81_Living_Peasant16", lambda r: r["track"] == "B81_Living_Peasant16", False),
        ("B81_Living_GladElite12", lambda r: r["track"] == "B81_Living_GladElite12", False),
        ("B81_Living_EarlyMid9", lambda r: r["track"] == "B81_Living_EarlyMid9", False),
        ("B81_Living_Beasts4", lambda r: "Beast" in r["key"], False),
        ("B81_Living_All20", lambda r: r["track"].startswith("B81_Living_"), False),
        ("B81_All_PvE56", lambda r: not r["is_mirror"], False),
        ("B81_Mirror_6", lambda r: r["is_mirror"], True),
    ]

    print("\n" + "=" * 126)
    print("STRICT ONE-SHOT 3-WAY BLIND81 SUMMARY (Frozen Layer-1 Gates: undead_gate_score for PvE, mir_gate_score for Mirror)")
    print("=" * 126)
    hdr = (
        f"{'Slice':<24} {'n':>3} | {'PlanA WR/Sc':>14} | {'G80 WR/Sc (dSc vs A)':>23} | "
        f"{'G81 WR/Sc (dSc vs A)':>23} | {'G81 vs G80 (dSc, Flips, t)':>28}"
    )
    print(hdr)
    print("-" * 126)

    summary_rows = {}
    for name, pred, is_mir in slices:
        sub_k = [k for k in keys if pred(ra[k])]
        ba = [ra[k] for k in sub_k]
        b80 = [r80[k] for k in sub_k]
        b81 = [r81[k] for k in sub_k]
        s80_a = _paired_stats(ba, b80, is_mir)
        s81_a = _paired_stats(ba, b81, is_mir)
        s81_80 = _paired_stats(b80, b81, is_mir)
        summary_rows[name] = {
            "n": len(sub_k),
            "is_mirror": is_mir,
            "g80_vs_plana": s80_a,
            "g81_vs_plana": s81_a,
            "g81_vs_g80": s81_80,
        }
        print(
            f"{name:<24} {len(sub_k):3d} | "
            f"{s81_a['base_wr']:5.1f}%/{s81_a['base_gate']:6.2f} | "
            f"{s80_a['cand_wr']:5.1f}%/{s80_a['cand_gate']:6.2f} ({s80_a['d_gate']:+6.2f}) | "
            f"{s81_a['cand_wr']:5.1f}%/{s81_a['cand_gate']:6.2f} ({s81_a['d_gate']:+6.2f}) | "
            f"{s81_80['d_gate']:+6.2f} ({s81_80['flips']:>6}, t={s81_80['paired_t']:+5.2f})"
        )

    all_a = [ra[k] for k in keys]
    all_80 = [r80[k] for k in keys]
    all_81 = [r81[k] for k in keys]
    s80_all = _paired_stats(all_a, all_80, False)
    s81_all = _paired_stats(all_a, all_81, False)
    s81_80_all = _paired_stats(all_80, all_81, False)
    print("-" * 126)
    print(
        f"{'B81_ALL_62 (Win/CD)':<24} {len(keys):3d} | "
        f"{s81_all['base_wr']:5.1f}%/CD={s81_all['base_cd']:.2f} | "
        f"{s80_all['cand_wr']:5.1f}%/CD={s80_all['cand_cd']:.2f} ({s80_all['flips']}) | "
        f"{s81_all['cand_wr']:5.1f}%/CD={s81_all['cand_cd']:.2f} ({s81_all['flips']}) | "
        f"G81vA z={s81_all['mcnemar_z']:+.2f} | G81v80 {s81_80_all['flips']} z={s81_80_all['mcnemar_z']:+.2f}"
    )
    print("=" * 126)
    print("Telemetry:")
    for lbl, d in (("PlanA_G75", da), ("PlanB_G80_4.15M", d80), ("PlanB_G81_4.15M", d81)):
        t = d["telemetry"]
        print(
            f"  {lbl:<16}: wall={t['wall_sec']:6.1f}s | nodes={t['nodes']:4d} | "
            f"P50={t['p50_ms']:5.1f}ms P95={t['p95_ms']:5.1f}ms Max={t['max_ms']:5.1f}ms | "
            f"AvgSims={t['avg_sims']:6.1f} | maxD={t['max_depth']} | Ov%={t.get('override_rate_pct', 0.0):.2f}%"
        )

    if out_json is not None:
        out_json.write_text(
            json.dumps(
                {
                    "slices": summary_rows,
                    "all_62": {
                        "g80_vs_plana": s80_all,
                        "g81_vs_plana": s81_all,
                        "g81_vs_g80": s81_80_all,
                    },
                    "telemetry": {
                        "plana": da["telemetry"],
                        "gen80": d80["telemetry"],
                        "gen81": d81["telemetry"],
                    },
                },
                indent=2,
            ),
            encoding="utf-8",
        )
        print(f"Saved 3-way summary JSON -> {out_json}")


def summarize_two_way(p_plana: pathlib.Path, p_g81: pathlib.Path, out_json: pathlib.Path | None = None):
    da = json.loads(p_plana.read_text("utf-8"))
    d81 = json.loads(p_g81.read_text("utf-8"))

    ra = {r["key"]: r for r in da["results"]}
    r81 = {r["key"]: r for r in d81["results"]}
    keys = sorted(ra.keys())
    assert set(keys) == set(r81.keys()), "Key mismatch across 2 arms!"

    slices = [
        ("B81_Champ_Pale", lambda r: r["track"] == "B81_Champ_Pale", False),
        ("B81_Scourge_Pale", lambda r: r["track"] == "B81_Scourge_Pale", False),
        ("B81_Pale_All36", lambda r: r["track"] in ("B81_Champ_Pale", "B81_Scourge_Pale"), False),
        ("B81_Living_MidLate12", lambda r: r["track"] == "B81_Living_MidLate12", False),
        ("B81_Living_Peasant16", lambda r: r["track"] == "B81_Living_Peasant16", False),
        ("B81_Living_GladElite12", lambda r: r["track"] == "B81_Living_GladElite12", False),
        ("B81_Living_EarlyMid9", lambda r: r["track"] == "B81_Living_EarlyMid9", False),
        ("B81_Living_Beasts4", lambda r: "Beast" in r["key"], False),
        ("B81_Living_All20", lambda r: r["track"].startswith("B81_Living_"), False),
        ("B81_All_PvE56", lambda r: not r["is_mirror"], False),
        ("B81_Mirror_6", lambda r: r["is_mirror"], True),
    ]

    print("\n" + "=" * 110)
    print("STRICT ONE-SHOT 2-WAY BLIND81 SUMMARY: Plan A Gen 75 vs Plan B Gen 81 (Frozen Layer-1 Gates)")
    print("=" * 110)
    hdr = (
        f"{'Slice':<24} {'n':>3} | {'PlanA WR/Sc':>14} | {'G81 WR/Sc (dSc vs A)':>23} | "
        f"{'Flips / z / t':>24} | {'CD A->81':>11}"
    )
    print(hdr)
    print("-" * 110)

    summary_rows = {}
    for name, pred, is_mir in slices:
        sub_k = [k for k in keys if pred(ra[k])]
        if not sub_k:
            continue
        ba = [ra[k] for k in sub_k]
        b81 = [r81[k] for k in sub_k]
        s81_a = _paired_stats(ba, b81, is_mir)
        summary_rows[name] = {"n": len(sub_k), "is_mirror": is_mir, "g81_vs_plana": s81_a}
        print(
            f"{name:<24} {len(sub_k):3d} | "
            f"{s81_a['base_wr']:5.1f}%/{s81_a['base_gate']:6.2f} | "
            f"{s81_a['cand_wr']:5.1f}%/{s81_a['cand_gate']:6.2f} ({s81_a['d_gate']:+6.2f}) | "
            f"{s81_a['flips']:>6} z={s81_a['mcnemar_z']:+5.2f} t={s81_a['paired_t']:+5.2f} | "
            f"{s81_a['base_cd']:4.2f}->{s81_a['cand_cd']:4.2f}"
        )

    all_a = [ra[k] for k in keys]
    all_81 = [r81[k] for k in keys]
    s81_all = _paired_stats(all_a, all_81, False)
    print("-" * 110)
    print(
        f"{'B81_ALL_62 (Win/CD)':<24} {len(keys):3d} | "
        f"{s81_all['base_wr']:5.1f}%/CD={s81_all['base_cd']:.2f} | "
        f"{s81_all['cand_wr']:5.1f}%/CD={s81_all['cand_cd']:.2f} ({s81_all['flips']}) | "
        f"z={s81_all['mcnemar_z']:+5.2f} t={s81_all['paired_t']:+5.2f}"
    )
    print("=" * 110)
    print("Telemetry:")
    for lbl, d in (("PlanA_G75", da), ("PlanB_G81_4.15M", d81)):
        t = d["telemetry"]
        print(
            f"  {lbl:<16}: wall={t['wall_sec']:6.1f}s | nodes={t['nodes']:4d} | "
            f"P50={t['p50_ms']:5.1f}ms P95={t['p95_ms']:5.1f}ms Max={t['max_ms']:5.1f}ms | "
            f"AvgSims={t['avg_sims']:6.1f} | maxD={t['max_depth']} | Ov%={t.get('override_rate_pct', 0.0):.2f}%"
        )

    if out_json is not None:
        out_json.write_text(
            json.dumps(
                {
                    "slices": summary_rows,
                    "all_62": {"g81_vs_plana": s81_all},
                    "telemetry": {"plana": da["telemetry"], "gen81": d81["telemetry"]},
                },
                indent=2,
            ),
            encoding="utf-8",
        )
        print(f"Saved 2-way summary JSON -> {out_json}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--arm", choices=["plana", "gen80", "gen81"], default="")
    ap.add_argument("--budget-ms", type=int, default=160)
    ap.add_argument("--rust-budget-ms", type=int, default=145)
    ap.add_argument("--n-beliefs", type=int, default=12)
    ap.add_argument("--out-json", type=str, default="")
    ap.add_argument("--summarize", nargs=3, metavar=("PLANA_JSON", "GEN80_JSON", "GEN81_JSON"))
    ap.add_argument("--summarize-2way", nargs=2, metavar=("PLANA_JSON", "GEN81_JSON"))
    args = ap.parse_args()

    if args.summarize_2way:
        out_p = pathlib.Path(args.out_json) if args.out_json else None
        summarize_two_way(pathlib.Path(args.summarize_2way[0]), pathlib.Path(args.summarize_2way[1]), out_p)
        return

    if args.summarize:
        out_p = pathlib.Path(args.out_json) if args.out_json else None
        summarize_three_way(pathlib.Path(args.summarize[0]), pathlib.Path(args.summarize[1]), pathlib.Path(args.summarize[2]), out_p)
        return

    assert args.arm and args.out_json, "Must provide --arm and --out-json (or --summarize / --summarize-2way)"
    run_arm(args.arm, args.budget_ms, args.rust_budget_ms, args.n_beliefs, pathlib.Path(args.out_json))


if __name__ == "__main__":
    main()
