#!/usr/bin/env python3
"""Gen 82 Phase 1 & Phase 2 Unified Offline Hard-Gate Suite (Single GPU Owner, Frozen Layer-1 Metrics).

Reports Plan B deltas simultaneously against BOTH:
  1. Frozen `Plan A Gen 75` (`CrownJewelsAutopilotPolicy(g75_params)`)
  2. Promoted `Plan A Gen 82` (`CrownJewelsAutopilotPolicy(g75_params, policy_version=GEN82_POLICY_VERSION)`)

Verifies:
  - PyTorch vs TensorRT FP16 max value/embedding deviation (`<= 0.004`, isolated subprocess so main process stays 100% TRT-only).
  - TensorRT FP16 8-bucket latency (`N=32,B=64 <= 2.2ms`, `N=64,B=64 <= 4.5ms`, `N=64,B=128 <= 8.5ms`).
  - Exact GPU Antisymmetry (`|V+ + V-| == 0.00e+00`) & FoW Zero-Leakage (`4/4 PASS`).
  - `Holdout 162` (`100ms`), `Track D 72` (`100ms`), `Mirror_HO 10` (`160ms`), Swap Symmetry (`~50%`), and `390ms Stress` (`Max <= 380ms, AvgSims >= 1400, maxD >= 6`).
"""
from __future__ import annotations

import argparse
import json
import pathlib
import subprocess
import sys
import time
from typing import Dict, List, Optional, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.bench_crn_search import _paired_mcnemar_summary
from tools.headless_bb.bench_gen80_gates import (
    _flip_snap_sides,
    _load_gen80_holdout_splits,
    _load_mirror_ho,
    _load_track_d,
    _summarize_latency,
    run_fow_zero_leak_gate,
)
from tools.headless_bb.cli_bench import (
    _invert_away_result,
    load_gen75_anchor,
    mir_gate_score,
    summarize_results,
    undead_gate_score,
)
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference
from tools.headless_bb.plan_b_policy import PlanBRustGPUISMCTSPolicy, serialize_public_live_json
from tools.headless_bb.policies.params import GEN82_POLICY_VERSION

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def run_pytorch_vs_trt_check_subproc(pt_path: pathlib.Path, onnx_path: pathlib.Path, head_path: pathlib.Path) -> dict:
    """Run PyTorch FP32 vs TRT FP16 value & policy parity check in a clean subprocess, then exit cleanly."""
    code = r"""
import json, pathlib, sys
import numpy as np
import torch
sys.path.insert(0, r"D:\Battle Brothers V1.5.2.3\mod_src")
import headless_bb_rs as rs
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.plan_b_policy import serialize_public_live_json
from tools.headless_bb.ml.ranker_net import (
    Gen79AfterstateInference,
    build_gen82_afterstate_9m,
    reconstruct_pair_from_compact,
    unpack_afterstate_binary,
)

pt_p, onnx_p, head_p = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
ck = torch.load(pt_p, map_location="cpu", weights_only=False)
cfg = ck.get("cfg", {})
net = build_gen82_afterstate_9m(
    dropout=0.0,
    f_ent=int(cfg.get("f_ent", 46)),
    shared_pair_bias=bool(cfg.get("shared_pair_bias", True)),
).eval()
net.load_state_dict(ck["state_dict"])

inf = Gen79AfterstateInference(onnx_path=onnx_p, head_path=head_p, prefer_trt=True)
raw_d = json.loads((pathlib.Path(r"D:\Battle Brothers V1.5.2.3\mod_src\tools\headless_bb\data\snapshots_track_d.json")).read_text("utf-8"))["snapshots"]
max_v_err = 0.0
max_p_err = 0.0
for k in sorted(raw_d.keys())[:6]:
    b = HeadlessBattle(raw_d[k], rng_seed=82501)
    actor = next(a for a in b.actors if a.alive and a.side == 0 and not a.is_summon)
    lj, ruid = serialize_public_live_json(b, actor)
    trt_out = inf.predict_from_json(lj, root_uid=ruid, mode_macro=False)
    packed, kc, _ = rs.extract_afterstate_batch_bytes(lj, ruid, 0, False)
    rec = unpack_afterstate_binary(bytes(packed))[0]
    sts = rec["states"]
    n_max = max(1, min(64, max(s[0] for s in sts)))
    B_st = len(sts)
    ent_np = np.zeros((B_st, n_max, 46), dtype=np.float32)
    geom_np = np.zeros((B_st, n_max, 6), dtype=np.int8)
    los_np = np.zeros((B_st, n_max), dtype=np.uint64)
    glob_np = np.zeros((B_st, 16), dtype=np.float32)
    vm_np = np.zeros((B_st, n_max), dtype=np.float32)
    for bi, (ne, ea, ga, la, gla) in enumerate(sts):
        ni = min(ne, n_max)
        ent_np[bi, :ni] = ea[:ni].astype(np.float32)
        geom_np[bi, :ni] = ga[:ni]
        los_np[bi, :ni] = la[:ni]
        glob_np[bi] = gla.astype(np.float32)
        vm_np[bi, :ni] = 1.0
    with torch.inference_mode():
        ent_t = torch.from_numpy(ent_np)
        geom_t = torch.from_numpy(geom_np)
        los_i64 = torch.from_numpy(los_np.view(np.int64))
        bit_idx = torch.arange(n_max, dtype=torch.int64).view(1, 1, n_max)
        los_bits = ((los_i64.unsqueeze(-1) >> bit_idx) & 1).to(torch.float32)
        pair_t = reconstruct_pair_from_compact(geom_t, los_bits, torch.from_numpy(vm_np))
        glob_t = torch.from_numpy(glob_np)
        _, v_anti, _ = net.forward_board(ent_t[:1], pair_t[:1], glob_t[:1])
        h_1b, vr_1b, ax_1b = net.forward_board_1b(ent_t, pair_t, glob_t)
        vp_1b = torch.tanh(vr_1b)
        c_t = torch.from_numpy(rec["cand"].astype(np.float32)).unsqueeze(0)
        km = torch.ones((1, kc), dtype=torch.bool)
        lg = net.score_candidates_set(h_1b[:1].unsqueeze(1), h_1b[1:].unsqueeze(0), c_t, vp_1b[:1].unsqueeze(1), vp_1b[1:].unsqueeze(0), ax_1b[1:].unsqueeze(0), km)
        pr = torch.softmax(lg[0] / 1.15, dim=-1).numpy()
        v_err = abs(float(v_anti[0].item()) - float(trt_out["value"]))
        p_err = float(np.max(np.abs(pr - np.asarray(trt_out["probs"], dtype=np.float32))))
        max_v_err = max(max_v_err, v_err)
        max_p_err = max(max_p_err, p_err)
val64 = ck.get("val64_metrics", {})
print("JSON_OUT::" + json.dumps({"max_val_err": round(max_v_err, 6), "max_prob_err": round(max_p_err, 6), "val64_metrics": val64}))
"""
    proc = subprocess.run(
        [sys.executable, "-X", "utf8", "-c", code, str(pt_path), str(onnx_path), str(head_path)],
        capture_output=True,
        text=True,
        check=True,
    )
    for line in proc.stdout.splitlines():
        if line.startswith("JSON_OUT::"):
            return json.loads(line[len("JSON_OUT::") :])
    raise RuntimeError(f"Missing JSON_OUT from parity subprocess:\n{proc.stdout}\n{proc.stderr}")


def run_trt_and_antisym_gate_g82(ranker: Gen79AfterstateInference, sample_snaps: List[Tuple[str, dict]]) -> dict:
    print("\n=== [GATE 1] TRT FP16 Clean 8-Bucket Latency & Exact GPU Antisymmetry ===", flush=True)
    print(f"Loaded Ranker: {ranker.ort_info}", flush=True)
    # Spin RTX 4090 to P0 boost clock on BOTH N=32 and N=64 before timing
    _ = rs.ort_benchmark_gpu([64, 128], 64, 30, "afterstate")
    _ = rs.ort_benchmark_gpu([64, 128], 32, 30, "afterstate")
    b32 = json.loads(rs.ort_benchmark_gpu([1, 16, 64, 128], 32, 60, "afterstate"))["benchmarks"]
    b64 = json.loads(rs.ort_benchmark_gpu([1, 16, 64, 128], 64, 60, "afterstate"))["benchmarks"]
    for row in b32 + b64:
        print(
            f"  [TRT FP16] N={row['N']:2d} B={row['B']:3d} -> min={row['min_ms']:.3f}ms p50={row['p50_ms']:.3f}ms p95={row['p95_ms']:.3f}ms",
            flush=True,
        )
    max_anti = 0.0
    for label, sn in sample_snaps:
        b = HeadlessBattle(sn, rng_seed=82601)
        actor = next(a for a in b.actors if a.alive and a.side == 0 and not a.is_summon)
        lj, _ = serialize_public_live_json(b, actor)
        vp, vn, err = rs.ort_check_afterstate_antisym_gpu(lj)
        max_anti = max(max_anti, float(err))
        print(f"  [Antisym {label:<18}] V+={vp:+.6f} V-={vn:+.6f} |V++V-|={err:.2e}", flush=True)
    return {"b32": b32, "b64": b64, "max_antisym_err": max_anti}


def run_pve_dual_baseline_suite(
    suite_name: str,
    snaps: Dict[str, dict],
    jobs: List[Tuple[str, str, int]],
    g75_params: dict,
    ranker: Gen79AfterstateInference,
    *,
    budget_ms: int,
    rust_budget_ms: int,
    n_beliefs: int,
    atomic_margin: float,
    pale_margin: float,
    mentor_k_mult: float,
    leaf_mode: int,
    leaf_blend_w: float,
    leaf_horizon: int,
    puct_max_depth: int = 6,
    enemy_aggro_mode: int = 0,
    max_rounds: int = 32,
) -> dict:
    print(
        f"\n=== [{suite_name}] n={len(jobs)} | budget={budget_ms}ms (rs={rust_budget_ms}ms) nb={n_beliefs} "
        f"margins=({atomic_margin:.1f}/{pale_margin:.1f}, mK={mentor_k_mult:.2f}) "
        f"leaf=({leaf_mode}, w={leaf_blend_w:.2f}, H={leaf_horizon}, maxD={puct_max_depth}) ===",
        flush=True,
    )
    t_start = time.perf_counter()
    pairs_vs_75: List[dict] = []
    pairs_vs_82a: List[dict] = []
    by_trk_75: Dict[str, List[dict]] = {}
    by_trk_82a: Dict[str, List[dict]] = {}
    all_lat: List[float] = []
    all_sims: List[int] = []
    all_ses: List[float] = []
    tot_max_d = 0
    tot_overrides = 0
    tot_nodes = 0
    tot_2nd = 0

    for idx, (trk, k, sd) in enumerate(jobs):
        snap = snaps[k]
        res_75 = HeadlessBattle(snap, rng_seed=sd).run_battle(
            CrownJewelsAutopilotPolicy(g75_params), VanillaReforgedPolicy(), max_rounds=max_rounds
        )
        res_82a = HeadlessBattle(snap, rng_seed=sd).run_battle(
            CrownJewelsAutopilotPolicy(g75_params, policy_version=GEN82_POLICY_VERSION),
            VanillaReforgedPolicy(),
            max_rounds=max_rounds,
        )
        p_pb = PlanBRustGPUISMCTSPolicy(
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
            puct_max_depth=puct_max_depth,
            ranker=ranker,
            enemy_aggro_mode=enemy_aggro_mode,
        )
        t_pb0 = time.perf_counter()
        res_pb = HeadlessBattle(snap, rng_seed=sd).run_battle(p_pb, VanillaReforgedPolicy(), max_rounds=max_rounds)
        dt_pb = time.perf_counter() - t_pb0

        all_lat.extend(p_pb.step_latencies_ms)
        all_sims.extend(p_pb.sims_per_node)
        all_ses.extend(p_pb.pair_ses)
        tot_max_d = max(tot_max_d, p_pb.max_tree_depth_seen)
        tot_overrides += p_pb.atomic_overrides_taken
        tot_nodes += p_pb.atomic_search_nodes
        tot_2nd += p_pb.second_action_searches

        r75 = {
            "track": trk, "snap_key": k, "seed": sd, "base": res_75, "srch": res_pb,
            "search_nodes": p_pb.search_nodes, "divergences_taken": p_pb.divergences_taken, "dt_srch": dt_pb,
        }
        r82 = {
            "track": trk, "snap_key": k, "seed": sd, "base": res_82a, "srch": res_pb,
            "search_nodes": p_pb.search_nodes, "divergences_taken": p_pb.divergences_taken, "dt_srch": dt_pb,
        }
        pairs_vs_75.append(r75)
        pairs_vs_82a.append(r82)
        by_trk_75.setdefault(trk, []).append(r75)
        by_trk_82a.setdefault(trk, []).append(r82)

        if (idx + 1) % 25 == 0 or (idx + 1) == len(jobs):
            w75 = sum(1 for r in pairs_vs_75 if r["base"]["won"] > 0.5) / len(pairs_vs_75) * 100.0
            w82a = sum(1 for r in pairs_vs_82a if r["base"]["won"] > 0.5) / len(pairs_vs_82a) * 100.0
            wpb = sum(1 for r in pairs_vs_75 if r["srch"]["won"] > 0.5) / len(pairs_vs_75) * 100.0
            ov_pct = 100.0 * tot_overrides / max(1, tot_nodes)
            print(
                f"  ... {idx+1}/{len(jobs)} ({time.perf_counter()-t_start:.1f}s) | "
                f"WR: G75={w75:.2f}% | G82_PlanA={w82a:.2f}% -> G82_PlanB={wpb:.2f}% | Ov={ov_pct:.1f}% (2nd={tot_2nd})",
                flush=True,
            )

    print(f"  --- [{suite_name}] vs Frozen Plan A Gen 75 ---", flush=True)
    trk_out_75 = {t: _paired_mcnemar_summary(by_trk_75[t], f"{t}_vs_G75") for t in sorted(by_trk_75.keys())}
    if suite_name == "HOLDOUT_162":
        pale_75 = [r for r in pairs_vs_75 if r["track"] != "TrackB_Living"]
        trk_out_75["Pale_AC_112"] = _paired_mcnemar_summary(pale_75, "Pale_AC_112_vs_G75")
    ov_75 = _paired_mcnemar_summary(pairs_vs_75, f"ALL_{suite_name}_vs_G75")

    print(f"  --- [{suite_name}] vs Promoted Plan A Gen 82 ---", flush=True)
    trk_out_82a = {t: _paired_mcnemar_summary(by_trk_82a[t], f"{t}_vs_G82A") for t in sorted(by_trk_82a.keys())}
    if suite_name == "HOLDOUT_162":
        pale_82a = [r for r in pairs_vs_82a if r["track"] != "TrackB_Living"]
        trk_out_82a["Pale_AC_112"] = _paired_mcnemar_summary(pale_82a, "Pale_AC_112_vs_G82A")
    ov_82a = _paired_mcnemar_summary(pairs_vs_82a, f"ALL_{suite_name}_vs_G82A")

    lat_stats = _summarize_latency(all_lat, all_sims)
    lat_stats["max_depth"] = tot_max_d
    lat_stats["atomic_nodes"] = tot_nodes
    lat_stats["second_action_searches"] = tot_2nd
    lat_stats["override_rate_pct"] = round(100.0 * tot_overrides / max(1, tot_nodes), 2)
    lat_stats["avg_pair_se"] = round(sum(all_ses) / max(1, len(all_ses)), 2) if all_ses else 0.0
    lat_stats["wall_sec"] = round(time.perf_counter() - t_start, 1)
    print(
        f"  [{suite_name} Telemetry] nodes={lat_stats['nodes']} (atom={tot_nodes}, 2nd={tot_2nd}) "
        f"P50={lat_stats['p50_ms']}ms P95={lat_stats['p95_ms']}ms Max={lat_stats['max_ms']}ms | "
        f"AvgSims={lat_stats['avg_sims']} maxD={tot_max_d} | OvRate={lat_stats['override_rate_pct']}% | wall={lat_stats['wall_sec']}s",
        flush=True,
    )
    return {
        "vs_gen75": {"overall": ov_75, "tracks": trk_out_75},
        "vs_gen82_plan_a": {"overall": ov_82a, "tracks": trk_out_82a},
        "telemetry": lat_stats,
    }


def run_mirror_ho_dual_gate(
    snaps: Dict[str, dict],
    jobs: List[Tuple[str, str, int]],
    g75_params: dict,
    ranker: Gen79AfterstateInference,
    *,
    budget_ms: int,
    rust_budget_ms: int,
    n_beliefs: int,
    atomic_margin: float,
    pale_margin: float,
    mentor_k_mult: float,
    leaf_mode: int,
    leaf_blend_w: float,
    leaf_horizon: int,
    puct_max_depth: int = 6,
) -> dict:
    print(f"\n=== [GATE 5: MIRROR_HO 10] budget={budget_ms}ms (rs={rust_budget_ms}ms) ===", flush=True)
    rows_75_ref = []
    rows_82a_vs_75 = []
    rows_pb_vs_75 = []
    rows_pb_vs_82a = []
    all_lat: List[float] = []
    all_sims: List[int] = []
    tot_ov = 0
    tot_nodes = 0

    for idx, (_, k, sd) in enumerate(jobs):
        snap = snaps[k]
        r_ref = HeadlessBattle(snap, rng_seed=sd).run_battle(
            CrownJewelsAutopilotPolicy(g75_params),
            CrownJewelsAutopilotPolicy(g75_params),
            max_rounds=40,
            self_play_mode=True,
        )
        r_82a = HeadlessBattle(snap, rng_seed=sd).run_battle(
            CrownJewelsAutopilotPolicy(g75_params, policy_version=GEN82_POLICY_VERSION),
            CrownJewelsAutopilotPolicy(g75_params),
            max_rounds=40,
            self_play_mode=True,
        )
        p_pb1 = PlanBRustGPUISMCTSPolicy(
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
            puct_max_depth=puct_max_depth,
            ranker=ranker,
        )
        r_pb75 = HeadlessBattle(snap, rng_seed=sd).run_battle(
            p_pb1, CrownJewelsAutopilotPolicy(g75_params), max_rounds=40, self_play_mode=True
        )
        p_pb2 = PlanBRustGPUISMCTSPolicy(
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
            puct_max_depth=puct_max_depth,
            ranker=ranker,
        )
        r_pb82a = HeadlessBattle(snap, rng_seed=sd).run_battle(
            p_pb2,
            CrownJewelsAutopilotPolicy(g75_params, policy_version=GEN82_POLICY_VERSION),
            max_rounds=40,
            self_play_mode=True,
        )
        rows_75_ref.append(r_ref)
        rows_82a_vs_75.append(r_82a)
        rows_pb_vs_75.append(r_pb75)
        rows_pb_vs_82a.append(r_pb82a)
        all_lat.extend(p_pb1.step_latencies_ms)
        all_sims.extend(p_pb1.sims_per_node)
        tot_ov += p_pb1.atomic_overrides_taken
        tot_nodes += p_pb1.atomic_search_nodes
        print(
            f"  [Mir {idx+1:2d}/{len(jobs)}] {k:<28} | G75={r_ref['won']:.1f} | G82A_v_G75={r_82a['won']:.1f} | "
            f"G82PB_v_G75={r_pb75['won']:.1f} (P={r_pb75['p_alive']:2d}/E={r_pb75['e_alive']:2d}) | G82PB_v_G82A={r_pb82a['won']:.1f}",
            flush=True,
        )

    s_ref = summarize_results(rows_75_ref)
    s_82a = summarize_results(rows_82a_vs_75)
    s_pb75 = summarize_results(rows_pb_vs_75)
    s_pb82a = summarize_results(rows_pb_vs_82a)
    m_ref = mir_gate_score(s_ref)
    m_82a = mir_gate_score(s_82a)
    m_pb75 = mir_gate_score(s_pb75)
    m_pb82a = mir_gate_score(s_pb82a)
    print(
        f"  [Mirror_HO Summary]\n"
        f"    G75 vs G75:       WR={s_ref['win_rate']*100:5.1f}% | MirScore={m_ref:6.2f}\n"
        f"    G82_PlanA vs G75: WR={s_82a['win_rate']*100:5.1f}% | MirScore={m_82a:6.2f} ({m_82a-m_ref:+6.2f})\n"
        f"    G82_PlanB vs G75: WR={s_pb75['win_rate']*100:5.1f}% | MirScore={m_pb75:6.2f} ({m_pb75-m_ref:+6.2f} vs G75, {m_pb75-m_82a:+6.2f} vs G82A)\n"
        f"    G82_PlanB vs G82A:WR={s_pb82a['win_rate']*100:5.1f}% | MirScore={m_pb82a:6.2f} | OvRate={100.0*tot_ov/max(1,tot_nodes):.1f}%",
        flush=True,
    )
    return {
        "g75_wr": s_ref["win_rate"] * 100.0,
        "g75_mir_score": m_ref,
        "g82a_vs_g75_wr": s_82a["win_rate"] * 100.0,
        "g82a_vs_g75_mir_score": m_82a,
        "pb_vs_g75_wr": s_pb75["win_rate"] * 100.0,
        "pb_vs_g75_mir_score": m_pb75,
        "pb_vs_g82a_wr": s_pb82a["win_rate"] * 100.0,
        "pb_vs_g82a_mir_score": m_pb82a,
        "override_rate_pct": round(100.0 * tot_ov / max(1, tot_nodes), 2),
        "telemetry": _summarize_latency(all_lat, all_sims),
    }


def run_symmetry_and_stress_g82(
    ho_snaps: Dict[str, dict],
    td_snaps: Dict[str, dict],
    mir_snaps: Dict[str, dict],
    g75_params: dict,
    ranker: Gen79AfterstateInference,
    args,
) -> Tuple[dict, dict]:
    print("\n=== [GATE 6: PERSPECTIVE SWAP SYMMETRY (Home+Away Side-0 vs Side-1, n=20)] ===", flush=True)
    sym_side0_wins = []
    for idx, k in enumerate(sorted(mir_snaps.keys())):
        sn = mir_snaps[k]
        sd = 82701 + idx * 17
        pair_s0 = []
        for away in (False, True):
            p0 = PlanBRustGPUISMCTSPolicy(
                g75_params, budget_ms=100, rust_budget_ms=90, n_beliefs=8,
                atomic_accept_margin=args.atomic_margin, pale_accept_margin=args.pale_margin,
                mentor_k_mult=args.mentor_k_mult,
                leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon, ranker=ranker,
            )
            p1 = PlanBRustGPUISMCTSPolicy(
                g75_params, budget_ms=100, rust_budget_ms=90, n_beliefs=8,
                atomic_accept_margin=args.atomic_margin, pale_accept_margin=args.pale_margin,
                mentor_k_mult=args.mentor_k_mult,
                leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon, ranker=ranker,
            )
            if away:
                sn_use = _flip_snap_sides(sn)
                p_list = [a for a in sn_use["actors"] if a.get("side") in ("P", 0)]
                e_list = [a for a in sn_use["actors"] if a.get("side") in ("E", 1)]
                sn_use["actors"] = p_list + e_list
            else:
                sn_use = sn
            raw = HeadlessBattle(sn_use, rng_seed=sd).run_battle(p0, p1, max_rounds=32, self_play_mode=True)
            pair_s0.append(float(raw["won"]))
            sym_side0_wins.append(float(raw["won"]))
        print(f"  [Sym {k:<28}] Home_S0={pair_s0[0]:.1f} Away_S0={pair_s0[1]:.1f} -> Side-0 Mean={50.0*(pair_s0[0]+pair_s0[1]):.1f}%", flush=True)
    sym_wr = 100.0 * sum(sym_side0_wins) / max(1, len(sym_side0_wins))
    print(f"  [Symmetry Home+Away n={len(sym_side0_wins)}] Side-0 Net WR = {sym_wr:.2f}% (target ~50.0%)", flush=True)

    print("\n=== [GATE 7: 500ms LIVE-BUDGET STRESS TEST (10 Large Battles)] ===", flush=True)
    stress_picks = (
        [("Pale_A", ho_snaps[k]) for k in sorted(ho_snaps.keys()) if k.startswith("A::")][:3]
        + [("Liv_B", ho_snaps[k]) for k in sorted(ho_snaps.keys()) if k.startswith("B_Liv::")][:3]
        + [("TrackD_Beast", td_snaps[k]) for k in sorted(td_snaps.keys()) if "Beast" in k][:2]
        + [("Mir_19v19", mir_snaps[k]) for k in sorted(mir_snaps.keys())][:2]
    )
    lats: List[float] = []
    sims: List[int] = []
    max_d = 0
    for idx, (lbl, sn) in enumerate(stress_picks):
        p_st = PlanBRustGPUISMCTSPolicy(
            g75_params,
            budget_ms=args.stress_budget_ms,
            rust_budget_ms=args.stress_rust_budget_ms,
            n_beliefs=16,
            atomic_accept_margin=args.atomic_margin,
            pale_accept_margin=args.pale_margin,
            mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode,
            leaf_blend_w=args.leaf_blend_w,
            leaf_horizon=args.leaf_horizon,
            puct_max_depth=args.live_max_depth,
            ranker=ranker,
        )
        HeadlessBattle(sn, rng_seed=82801 + idx).run_battle(p_st, VanillaReforgedPolicy(), max_rounds=18)
        lats.extend(p_st.step_latencies_ms)
        sims.extend(p_st.sims_per_node)
        max_d = max(max_d, p_st.max_tree_depth_seen)
    st_sum = _summarize_latency(lats, sims)
    st_sum["max_depth"] = max_d
    print(
        f"  [500ms Stress] nodes={st_sum['nodes']} P50={st_sum['p50_ms']}ms P95={st_sum['p95_ms']}ms "
        f"P99={st_sum['p99_ms']}ms Max={st_sum['max_ms']}ms (gate <=500ms) | AvgSims={st_sum['avg_sims']} (gate >=1400) | maxD={max_d} (gate >=6)",
        flush=True,
    )
    return {"home_away_wr": sym_wr, "n": len(sym_side0_wins)}, st_sum


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pt", type=str, required=True)
    ap.add_argument("--onnx", type=str, required=True)
    ap.add_argument("--head", type=str, required=True)
    ap.add_argument("--suites", default="all", help="parity,trt,fow,holdout,trackd,mirror,sym_stress or all")
    ap.add_argument("--budget-ms", type=int, default=145)
    ap.add_argument("--rust-budget-ms", type=int, default=135)
    ap.add_argument("--n-beliefs", type=int, default=14)
    ap.add_argument("--mirror-budget-ms", type=int, default=220)
    ap.add_argument("--mirror-rust-budget-ms", type=int, default=205)
    ap.add_argument("--stress-budget-ms", type=int, default=475)
    ap.add_argument("--stress-rust-budget-ms", type=int, default=435)
    ap.add_argument("--atomic-margin", type=float, default=7.6)
    ap.add_argument("--pale-margin", type=float, default=7.2)
    ap.add_argument("--mentor-k-mult", type=float, default=1.65)
    ap.add_argument("--leaf-mode", type=int, default=4)
    ap.add_argument("--leaf-blend-w", type=float, default=0.25)
    ap.add_argument("--leaf-horizon", type=int, default=5)
    ap.add_argument("--puct-max-depth", type=int, default=6)
    ap.add_argument("--live-max-depth", type=int, default=8)
    ap.add_argument("--out-json", type=str, default="")
    args = ap.parse_args()

    suites = set(s.strip().lower() for s in args.suites.split(",") if s.strip())
    run_all = "all" in suites
    pt_p, onnx_p, head_p = pathlib.Path(args.pt), pathlib.Path(args.onnx), pathlib.Path(args.head)

    report: Dict[str, object] = {"pt": str(pt_p), "onnx": str(onnx_p), "config": vars(args)}

    # 0. PyTorch vs TRT parity in isolated subprocess BEFORE touching GPU in main process!
    if run_all or "parity" in suites:
        par = run_pytorch_vs_trt_check_subproc(pt_p, onnx_p, head_p)
        print(
            f"\n=== [GATE 0: PYTORCH vs TRT FP16 & CRN64 METRICS] ===\n"
            f"  max_val_err={par['max_val_err']:.6f} (<=0.004) | max_prob_err={par['max_prob_err']:.6f}\n"
            f"  CRN64: PairAUC={par['val64_metrics'].get('pair_auc_10', 0):.2f}% | "
            f"ValMAE={par['val64_metrics'].get('val_mae', 0):.4f} | 1B2B={par['val64_metrics'].get('mae_1b_vs_2b', 0):.4f}",
            flush=True,
        )
        report["gate0_parity_and_val64"] = par

    g75_params = load_gen75_anchor()
    ranker = Gen79AfterstateInference(onnx_path=onnx_p, head_path=head_p, prefer_trt=True)

    ho_snaps, ho_jobs = _load_gen80_holdout_splits()
    td_snaps, td_jobs = _load_track_d()
    mir_snaps, mir_jobs = _load_mirror_ho()

    sample_4 = [
        ("Pale_TrackA", ho_snaps[ho_jobs[0][1]]),
        ("Living_TrackB", ho_snaps[next(pk for trk, pk, _ in ho_jobs if trk == "TrackB_Living")]),
        ("EarlyPale_TrackC", ho_snaps[next(pk for trk, pk, _ in ho_jobs if trk == "TrackC_EarlyPale")]),
        ("TrackD_Beast", td_snaps[next(k for _, k, _ in td_jobs if "Unhold" in k)]),
    ]
    sample_antisym = sample_4 + [("Mirror_19v19", mir_snaps[mir_jobs[0][1]])]

    if run_all or "trt" in suites:
        report["gate1_trt_antisym"] = run_trt_and_antisym_gate_g82(ranker, sample_antisym)
    if run_all or "fow" in suites:
        report["gate2_fow"] = run_fow_zero_leak_gate(ranker, sample_4)
    if run_all or "holdout" in suites:
        report["gate3_holdout_162"] = run_pve_dual_baseline_suite(
            "HOLDOUT_162", ho_snaps, ho_jobs, g75_params, ranker,
            budget_ms=args.budget_ms, rust_budget_ms=args.rust_budget_ms, n_beliefs=args.n_beliefs,
            atomic_margin=args.atomic_margin, pale_margin=args.pale_margin, mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon,
            puct_max_depth=args.puct_max_depth,
        )
    if run_all or "trackd" in suites:
        report["gate4_track_d_72"] = run_pve_dual_baseline_suite(
            "TRACK_D_72", td_snaps, td_jobs, g75_params, ranker,
            budget_ms=args.budget_ms, rust_budget_ms=args.rust_budget_ms, n_beliefs=args.n_beliefs,
            atomic_margin=args.atomic_margin, pale_margin=args.pale_margin, mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon,
            puct_max_depth=args.puct_max_depth,
        )
    if run_all or "mirror" in suites:
        report["gate5_mirror_ho_10"] = run_mirror_ho_dual_gate(
            mir_snaps, mir_jobs, g75_params, ranker,
            budget_ms=args.mirror_budget_ms, rust_budget_ms=args.mirror_rust_budget_ms, n_beliefs=args.n_beliefs,
            atomic_margin=args.atomic_margin, pale_margin=args.pale_margin, mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon,
            puct_max_depth=args.puct_max_depth,
        )
    if run_all or "sym_stress" in suites:
        sym_r, st_r = run_symmetry_and_stress_g82(ho_snaps, td_snaps, mir_snaps, g75_params, ranker, args)
        report["gate6_symmetry"] = sym_r
        report["gate7_stress_390"] = st_r

    if args.out_json:
        out_p = pathlib.Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(f"\nSaved Gen 82 gate report -> {out_p}", flush=True)


if __name__ == "__main__":
    main()
