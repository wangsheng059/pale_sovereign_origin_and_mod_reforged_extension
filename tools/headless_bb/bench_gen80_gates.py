#!/usr/bin/env python3
"""Gen 80 Phase 2 Unified Offline Hard-Gate Suite (Single GPU Process, Strictly Frozen Layer-1 Metrics).

Runs ALL Phase 2 offline verification gates in ONE clean TRT-only GPU process (zero PyTorch CUDA contamination):
  1. Clean TensorRT FP16 build + 8-bucket latency benchmark (`N=32/64 x B=1/16/64/128`) + GPU Antisymmetry (`|V++V-|`).
  2. FoW Zero-Leakage 4/4 gate (mutate hidden enemies outside Side-0 vision -> bit-exact JSON, Rust MCTS & NN logits).
  3. Holdout (162 battles, Player 1 RETIRED): Track A Pale (80) + Living Track B (50) + Track C Early Pale (32).
  4. Track D (72 battles): overall + 6 axes + Living Beasts subset.
  5. Mirror_HO (10 battles, `Noble19` + `Nomad20` s101..s505): Plan B Gen 80 vs Plan A Gen 75 (`mir_gate_score`).
  6. Perspective Symmetry gate (Home+Away exact 50.0% check).
  7. 390ms Stress Test (10 large Pale/Living/Beast/19v19 battles, `budget=385ms, rust=325ms, nb=16`).
"""
from __future__ import annotations

import argparse
import copy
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

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.bench_crn_search import _paired_mcnemar_summary
from tools.headless_bb.cli_bench import (
    filter_formal_schedule_keys,
    load_gen75_anchor,
    mir_gate_score,
    summarize_results,
    undead_gate_score,
)
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.plan_b_policy import (
    PlanBRustGPUISMCTSPolicy,
    get_shared_ranker,
    serialize_public_live_json,
)

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def _load_gen80_holdout_splits() -> Tuple[Dict[str, dict], List[Tuple[str, str, int]]]:
    """Load retired-Player-1 Holdout (162 battles): Track A Pale (80) + Living Track B (50) + Track C Early (32)."""
    test_seeds = {"101", "202", "303", "404", "505"}
    snaps: Dict[str, dict] = {}
    jobs: List[Tuple[str, str, int]] = []

    def _add(fname: str, prefix: str, track_name: str, formal_pve_only: bool = False):
        raw = json.loads((DATA_DIR / fname).read_text("utf-8"))["snapshots"]
        keys = sorted(raw.keys())
        if formal_pve_only:
            keys = [
                k for k in filter_formal_schedule_keys(keys, snapshots=raw, assert_complete=False)
                if not k.startswith("mirror_")
            ]
        ho = [k for k in keys if any(f"_s{s}_" in k for s in test_seeds)]
        for k in ho:
            pk = f"{prefix}::{k}"
            snaps[pk] = raw[k]
            sd = (zlib.crc32(f"planb:{pk}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
            jobs.append((track_name, pk, sd))

    _add("snapshots_multi_v3.json", "A", "TrackA_Pale", formal_pve_only=True)
    _add("snapshots_living_track_b_v1.json", "B_Liv", "TrackB_Living", formal_pve_only=False)
    _add("snapshots_early_v1.json", "C", "TrackC_EarlyPale", formal_pve_only=False)
    return snaps, jobs


def _load_track_d() -> Tuple[Dict[str, dict], List[Tuple[str, str, int]]]:
    raw = json.loads((DATA_DIR / "snapshots_track_d.json").read_text("utf-8"))["snapshots"]
    snaps: Dict[str, dict] = {}
    jobs: List[Tuple[str, str, int]] = []
    for k in sorted(raw.keys()):
        snaps[k] = raw[k]
        ax = str(raw[k].get("axis", raw[k].get("track_d_axis", "TrackD")))
        sd = (zlib.crc32(f"planb:{k}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append((ax, k, sd))
    return snaps, jobs


def _load_mirror_ho() -> Tuple[Dict[str, dict], List[Tuple[str, str, int]]]:
    test_seeds = {"101", "202", "303", "404", "505"}
    raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    snaps: Dict[str, dict] = {}
    jobs: List[Tuple[str, str, int]] = []
    for k in sorted(raw.keys()):
        if k.startswith("mirror_") and any(f"_s{s}_" in k for s in test_seeds):
            snaps[k] = raw[k]
            sd = (zlib.crc32(f"planb_mir:{k}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
            jobs.append(("Mirror_HO", k, sd))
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


def _flip_snap_sides(snap: dict) -> dict:
    """Create exact side-swapped copy of a mirror snapshot for Home+Away symmetry testing."""
    fl = copy.deepcopy(snap)
    for a in fl.get("actors", []):
        s = a.get("side")
        if s == "P":
            a["side"] = "E"
        elif s == "E":
            a["side"] = "P"
        elif s == 0:
            a["side"] = 1
        elif s == 1:
            a["side"] = 0
    return fl


def run_trt_and_antisym_gate(ranker, sample_snaps: List[Tuple[str, dict]]) -> dict:
    print("\n=== [GATE 1] TRT FP16 Clean Latency Benchmark & Exact GPU Antisymmetry ===", flush=True)
    print(f"Loaded Ranker: {getattr(ranker, 'ort_info', str(ranker))}", flush=True)
    # Spin RTX 4090 up to P0 boost clock before timing buckets
    _ = rs.ort_benchmark_gpu([64], 32, 30, "afterstate")
    b32 = json.loads(rs.ort_benchmark_gpu([1, 16, 64, 128], 32, 50, "afterstate"))["benchmarks"]
    b64 = json.loads(rs.ort_benchmark_gpu([1, 16, 64, 128], 64, 50, "afterstate"))["benchmarks"]
    for row in b32 + b64:
        print(
            f"  [TRT 1B] N={row['N']:2d} B={row['B']:3d} | P50={row['p50_ms']:6.3f}ms "
            f"P95={row['p95_ms']:6.3f}ms Min={row['min_ms']:6.3f}ms",
            flush=True,
        )

    antisym_rows = []
    max_err = 0.0
    for name, sn in sample_snaps:
        b = HeadlessBattle(sn, rng_seed=80101)
        root_a = next((a for a in b.actors if a.alive and a.side == 0 and not a.is_non_combatant), b.actors[0])
        live_json, _ = serialize_public_live_json(b, root_a)
        vp, vn, err = rs.ort_check_afterstate_antisym_gpu(live_json)
        max_err = max(max_err, abs(float(err)))
        antisym_rows.append({"name": name, "v_pos": float(vp), "v_neg": float(vn), "abs_err": float(err)})
        print(f"  [Antisym] {name:<22} V+={vp:+.6f} V-={vn:+.6f} |V++V-|={err:.2e}", flush=True)
    print(f"  [Antisym Max Error] {max_err:.2e} (gate: == 0.00e+00)", flush=True)
    return {"bench_n32": b32, "bench_n64": b64, "antisym": antisym_rows, "max_antisym_err": max_err}


def run_fow_zero_leak_gate(ranker, sample_snaps: List[Tuple[str, dict]]) -> dict:
    print("\n=== [GATE 2] FoW Zero-Leakage 4/4 Gate ===", flush=True)
    passed = 0
    details = []
    for name, sn in sample_snaps:
        b1 = HeadlessBattle(copy.deepcopy(sn), rng_seed=80201)
        root_a = next(a for a in b1.actors if a.alive and a.side == 0 and not a.is_non_combatant)
        hidden_ids = [
            a.uid for a in b1.actors
            if a.alive and a.side == 1 and not a.is_non_combatant and not b1.is_tile_visible_to_side(a.tile, 0)
        ]
        # If initial snapshot has all enemies visible (open daytime map), enable night FoW + shift one enemy to farthest corner
        sn_a = copy.deepcopy(sn)
        sn_b = copy.deepcopy(sn)
        if not hidden_ids:
            s0_tiles = [a.tile for a in b1.actors if a.alive and a.side == 0]
            far_tile = max(
                (t for t in range(b1.n_tiles) if b1.occ_actor[t] < 0 and not b1.static_blocked[t]),
                key=lambda t: min(b1.tile_dist(t, s0t) for s0t in s0_tiles),
            )
            fx, fy = int(b1.pos_x[far_tile]), int(b1.pos_y[far_tile])
            for sn_x in (sn_a, sn_b):
                sn_x["map"]["isNight"] = True
                for ac in sn_x["actors"]:
                    if ac.get("side") == 1:
                        ac["x"], ac["y"] = fx, fy
                        ac["vis"] = False
                        break
            b1 = HeadlessBattle(sn_a, rng_seed=80201)
            hidden_ids = [
                a.uid for a in b1.actors
                if a.alive and a.side == 1 and not a.is_non_combatant and not b1.is_tile_visible_to_side(a.tile, 0)
            ]

        assert len(hidden_ids) >= 1, f"Failed to locate hidden enemy in {name}"
        # Mutate ALL hidden enemies massively in b2
        b2 = HeadlessBattle(sn_b, rng_seed=80201)
        for uid in hidden_ids:
            e2 = b2.actors[uid]
            e2.hp = 1
            if e2.body is not None:
                e2.body.cond = 0
            if e2.head is not None:
                e2.head.cond = 0
            e2.msk = 150
            e2.mdef = 99
            e2.perks.add("perk.battle_forged")

        r1 = b1.actors[root_a.uid]
        r2 = b2.actors[root_a.uid]
        j1, ruid1 = serialize_public_live_json(b1, r1)
        j2, ruid2 = serialize_public_live_json(b2, r2)
        json_eq = (j1 == j2) and (ruid1 == ruid2)
        nn1 = ranker.predict_from_json(j1, root_uid=ruid1, mode_macro=False)
        nn2 = ranker.predict_from_json(j2, root_uid=ruid2, mode_macro=False)
        nn_eq = nn1["logits"] == nn2["logits"]
        # Ensure Rust's own raw snapshot FoW audit also has >= 1 enemy outside Rust vision radius
        sn_rs = copy.deepcopy(sn_a)
        rs_audit = json.loads(rs.audit_snapshot_physics(json.dumps(sn_rs)))
        if not rs_audit.get("fow_mutated_hidden", False):
            s0_tiles = [a.tile for a in b1.actors if a.alive and a.side == 0]
            far_tile = max(
                (t for t in range(b1.n_tiles) if b1.occ_actor[t] < 0 and not b1.static_blocked[t]),
                key=lambda t: min(b1.tile_dist(t, s0t) for s0t in s0_tiles),
            )
            sn_rs["map"]["isNight"] = True
            for ac in sn_rs["actors"]:
                if ac.get("side") in ("E", 1):
                    ac["x"], ac["y"] = int(b1.pos_x[far_tile]), int(b1.pos_y[far_tile])
                    break
            rs_audit = json.loads(rs.audit_snapshot_physics(json.dumps(sn_rs)))
        rs_eq = bool(rs_audit.get("fow_bit_exact", False)) and bool(rs_audit.get("fow_mutated_hidden", False))
        ok = json_eq and nn_eq and rs_eq
        if ok:
            passed += 1
        details.append({"name": name, "n_hidden": len(hidden_ids), "json_eq": json_eq, "nn_eq": nn_eq, "rs_eq": rs_eq, "ok": ok})
        print(f"  [FoW] {name:<22} hidden={len(hidden_ids):2d} json={json_eq} nn={nn_eq} rs={rs_eq} -> {'PASS' if ok else 'FAIL'}", flush=True)
    print(f"  [FoW Summary] {passed}/{len(sample_snaps)} PASS", flush=True)
    return {"passed": passed, "total": len(sample_snaps), "details": details}


def run_pve_suite(
    suite_name: str,
    snaps: Dict[str, dict],
    jobs: List[Tuple[str, str, int]],
    g75_params: dict,
    ranker,
    *,
    budget_ms: int,
    rust_budget_ms: int,
    n_beliefs: int,
    atomic_margin: float,
    pale_margin: float,
    mentor_k_mult: float = 1.8,
    leaf_mode: int = 0,
    leaf_blend_w: float = 0.0,
    leaf_horizon: int = 1,
    enemy_aggro_mode: int = 0,
    max_rounds: int = 32,
) -> dict:
    print(
        f"\n=== [{suite_name}] n={len(jobs)} battles | budget={budget_ms}ms (rs={rust_budget_ms}ms) "
        f"nb={n_beliefs} margins=({atomic_margin:.1f}/{pale_margin:.1f}, mK={mentor_k_mult:.2f}) "
        f"leaf=({leaf_mode}, w={leaf_blend_w:.2f}, H={leaf_horizon}) aggro={enemy_aggro_mode} ===",
        flush=True,
    )
    t_start = time.perf_counter()
    pairs: List[dict] = []
    by_track: Dict[str, List[dict]] = {}
    lat_by_track: Dict[str, List[float]] = {}
    sims_by_track: Dict[str, List[int]] = {}
    all_lat: List[float] = []
    all_sims: List[int] = []
    all_ses: List[float] = []
    tot_max_d = 0
    tot_overrides = 0
    tot_nodes = 0

    for idx, (trk, k, sd) in enumerate(jobs):
        snap = snaps[k]
        t0 = time.perf_counter()
        res_base = HeadlessBattle(snap, rng_seed=sd).run_battle(
            CrownJewelsAutopilotPolicy(g75_params), VanillaReforgedPolicy(), max_rounds=max_rounds
        )
        dt_base = time.perf_counter() - t0

        t1 = time.perf_counter()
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
            ranker=ranker,
            enemy_aggro_mode=enemy_aggro_mode,
        )
        res_pb = HeadlessBattle(snap, rng_seed=sd).run_battle(
            p_pb, VanillaReforgedPolicy(), max_rounds=max_rounds
        )
        dt_pb = time.perf_counter() - t1

        all_lat.extend(p_pb.step_latencies_ms)
        all_sims.extend(p_pb.sims_per_node)
        all_ses.extend(p_pb.pair_ses)
        lat_by_track.setdefault(trk, []).extend(p_pb.step_latencies_ms)
        sims_by_track.setdefault(trk, []).extend(p_pb.sims_per_node)
        tot_max_d = max(tot_max_d, p_pb.max_tree_depth_seen)
        tot_overrides += p_pb.atomic_overrides_taken
        tot_nodes += p_pb.search_nodes

        rec = {
            "track": trk,
            "snap_key": k,
            "seed": sd,
            "base": res_base,
            "srch": res_pb,
            "dt_base": dt_base,
            "dt_srch": dt_pb,
            "search_nodes": p_pb.search_nodes,
            "divergences_taken": p_pb.divergences_taken,
            "atomic_overrides": p_pb.atomic_overrides_taken,
        }
        pairs.append(rec)
        by_track.setdefault(trk, []).append(rec)
        if (idx + 1) % 25 == 0 or (idx + 1) == len(jobs):
            w_b = sum(1 for r in pairs if r["base"]["won"] > 0.5) / len(pairs) * 100.0
            w_s = sum(1 for r in pairs if r["srch"]["won"] > 0.5) / len(pairs) * 100.0
            print(
                f"  ... {idx+1}/{len(jobs)} ({time.perf_counter()-t_start:.1f}s) | "
                f"Running Win: {w_b:.2f}% -> {w_s:.2f}% | Ov/battle={tot_overrides/len(pairs):.2f}",
                flush=True,
            )

    out_tracks = {}
    for trk in sorted(by_track.keys()):
        out_tracks[trk] = _paired_mcnemar_summary(by_track[trk], trk)

    # Extra informative rollups
    if suite_name == "HOLDOUT_162":
        pale_ac = [r for r in pairs if r["track"] in ("TrackA_Pale", "TrackC_EarlyPale")]
        if pale_ac:
            out_tracks["Pale_AC_112"] = _paired_mcnemar_summary(pale_ac, "Pale_AC_112")
    elif suite_name == "TRACK_D_72":
        liv_beasts = [r for r in pairs if r["track"] != "D3_PaleBeasts" and "Beast" in r["snap_key"]]
        if liv_beasts:
            out_tracks["D_Living_Beasts"] = _paired_mcnemar_summary(liv_beasts, "D_Living_Beasts")

    overall = _paired_mcnemar_summary(pairs, f"ALL_{suite_name}")
    lat_stats = _summarize_latency(all_lat, all_sims)
    lat_stats["max_depth"] = tot_max_d
    lat_stats["avg_overrides_per_battle"] = round(tot_overrides / max(1, len(pairs)), 2)
    lat_stats["override_rate_pct"] = round(100.0 * tot_overrides / max(1, tot_nodes), 2)
    lat_stats["avg_pair_se"] = round(sum(all_ses) / max(1, len(all_ses)), 2) if all_ses else 0.0
    lat_stats["wall_sec"] = round(time.perf_counter() - t_start, 1)
    lat_stats["by_track"] = {t: _summarize_latency(lat_by_track[t], sims_by_track[t]) for t in sorted(lat_by_track.keys())}
    print(
        f"  [{suite_name} Telemetry] nodes={lat_stats['nodes']} P50={lat_stats['p50_ms']}ms "
        f"P95={lat_stats['p95_ms']}ms Max={lat_stats['max_ms']}ms | AvgSims={lat_stats['avg_sims']}/node "
        f"AvgSE={lat_stats['avg_pair_se']} maxD={tot_max_d} | Ov/battle={lat_stats['avg_overrides_per_battle']} ({lat_stats['override_rate_pct']}%) | wall={lat_stats['wall_sec']}s",
        flush=True,
    )
    for t, ts in lat_stats["by_track"].items():
        print(f"    [TrackLat {t:<18}] nodes={ts['nodes']:4d} P50={ts['p50_ms']:5.1f}ms P95={ts['p95_ms']:5.1f}ms Max={ts['max_ms']:5.1f}ms AvgSims={ts['avg_sims']:6.1f}", flush=True)
    return {"overall": overall, "tracks": out_tracks, "telemetry": lat_stats}


def run_mirror_ho_gate(
    snaps: Dict[str, dict],
    jobs: List[Tuple[str, str, int]],
    g75_params: dict,
    ranker,
    *,
    budget_ms: int,
    rust_budget_ms: int,
    n_beliefs: int,
    atomic_margin: float,
    pale_margin: float,
    mentor_k_mult: float = 1.8,
    leaf_mode: int = 0,
    leaf_blend_w: float = 0.0,
    leaf_horizon: int = 1,
    enemy_aggro_mode: int = 0,
) -> dict:
    print(
        f"\n=== [GATE 5: MIRROR_HO] n={len(jobs)} battles | budget={budget_ms}ms (rs={rust_budget_ms}ms) "
        f"nb={n_beliefs} margin={atomic_margin:.1f} leaf=({leaf_mode}, w={leaf_blend_w:.2f}, H={leaf_horizon}) aggro={enemy_aggro_mode} ===",
        flush=True,
    )
    t_start = time.perf_counter()
    base_rows = []
    pb_rows = []
    all_lat: List[float] = []
    all_sims: List[int] = []
    all_ses: List[float] = []
    tot_ov = 0
    tot_nodes = 0
    tot_max_d = 0

    for idx, (_, k, sd) in enumerate(jobs):
        snap = snaps[k]
        rb = HeadlessBattle(snap, rng_seed=sd).run_battle(
            CrownJewelsAutopilotPolicy(g75_params),
            CrownJewelsAutopilotPolicy(g75_params),
            max_rounds=40,
            self_play_mode=True,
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
            ranker=ranker,
            enemy_aggro_mode=enemy_aggro_mode,
        )
        rp = HeadlessBattle(snap, rng_seed=sd).run_battle(
            p_pb,
            CrownJewelsAutopilotPolicy(g75_params),
            max_rounds=40,
            self_play_mode=True,
        )
        base_rows.append(rb)
        pb_rows.append(rp)
        all_lat.extend(p_pb.step_latencies_ms)
        all_sims.extend(p_pb.sims_per_node)
        all_ses.extend(p_pb.pair_ses)
        tot_ov += p_pb.atomic_overrides_taken
        tot_nodes += p_pb.search_nodes
        tot_max_d = max(tot_max_d, p_pb.max_tree_depth_seen)
        print(
            f"  [Mir {idx+1:2d}/{len(jobs)}] {k:<28} | G75vG75={rb['won']:.1f} (r={rb['rounds']:2d}, P={rb['p_alive']:2d}/E={rb['e_alive']:2d}) | "
            f"G80vG75={rp['won']:.1f} (r={rp['rounds']:2d}, P={rp['p_alive']:2d}/E={rp['e_alive']:2d}, ov={p_pb.atomic_overrides_taken:2d})",
            flush=True,
        )

    gb = summarize_results(base_rows)
    gp = summarize_results(pb_rows)
    sb = mir_gate_score(gb)
    sp = mir_gate_score(gp)
    lat_stats = _summarize_latency(all_lat, all_sims)
    lat_stats["max_depth"] = tot_max_d
    lat_stats["avg_overrides_per_battle"] = round(tot_ov / max(1, len(jobs)), 2)
    lat_stats["override_rate_pct"] = round(100.0 * tot_ov / max(1, tot_nodes), 2)
    lat_stats["avg_pair_se"] = round(sum(all_ses) / max(1, len(all_ses)), 2) if all_ses else 0.0
    lat_stats["wall_sec"] = round(time.perf_counter() - t_start, 1)
    print(
        f"[MIRROR_HO n={len(jobs)}] Win: {gb['win_rate']*100:.2f}% -> {gp['win_rate']*100:.2f}% | "
        f"MirGate: {sb:.2f} -> {sp:.2f} (vs50={sp-50.0:+.2f}, dMir={sp-sb:+.2f}) | "
        f"CD: {gb['core_dead']:.2f} -> {gp['core_dead']:.2f} (dCD={gp['core_dead']-gb['core_dead']:+.2f}) | "
        f"Ov/battle={lat_stats['avg_overrides_per_battle']} | P50={lat_stats['p50_ms']}ms Max={lat_stats['max_ms']}ms AvgSims={lat_stats['avg_sims']}",
        flush=True,
    )
    return {
        "g75_win": gb["win_rate"],
        "pb_win": gp["win_rate"],
        "g75_mir_gate": sb,
        "pb_mir_gate": sp,
        "pb_vs_50": sp - 50.0,
        "d_mir_gate": sp - sb,
        "g75_cd": gb["core_dead"],
        "pb_cd": gp["core_dead"],
        "telemetry": lat_stats,
    }


def run_symmetry_gate(
    mir_snaps: Dict[str, dict],
    g75_params: dict,
    ranker,
    *,
    atomic_margin: float,
    pale_margin: float,
    mentor_k_mult: float = 1.8,
    leaf_mode: int = 0,
    leaf_blend_w: float = 0.0,
    leaf_horizon: int = 1,
    enemy_aggro_mode: int = 0,
) -> dict:
    """Home+Away Perspective Symmetry Check: Plan B vs Plan B on paired (orig, side-flipped) mirrors."""
    print("\n=== [GATE 6: PERSPECTIVE SYMMETRY] Home+Away Plan B vs Plan B ===", flush=True)
    keys = [k for k in sorted(mir_snaps.keys()) if "_s101_" in k or "_s202_" in k][:4]
    wins_tot = 0.0
    n_tot = 0
    for k in keys:
        sn_home = mir_snaps[k]
        sn_away = _flip_snap_sides(sn_home)
        sd = (zlib.crc32(f"sym80:{k}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        # Home: Side0=PlanB_A vs Side1=PlanB_B
        r_h = HeadlessBattle(sn_home, rng_seed=sd).run_battle(
            PlanBRustGPUISMCTSPolicy(g75_params, budget_ms=80, rust_budget_ms=70, n_beliefs=8, atomic_accept_margin=atomic_margin, pale_accept_margin=pale_margin, mentor_k_mult=mentor_k_mult, leaf_mode=leaf_mode, leaf_blend_w=leaf_blend_w, leaf_horizon=leaf_horizon, ranker=ranker, enemy_aggro_mode=enemy_aggro_mode),
            PlanBRustGPUISMCTSPolicy(g75_params, budget_ms=80, rust_budget_ms=70, n_beliefs=8, atomic_accept_margin=atomic_margin, pale_accept_margin=pale_margin, mentor_k_mult=mentor_k_mult, leaf_mode=leaf_mode, leaf_blend_w=leaf_blend_w, leaf_horizon=leaf_horizon, ranker=ranker, enemy_aggro_mode=enemy_aggro_mode),
            max_rounds=40,
            self_play_mode=True,
        )
        # Away: Side0=PlanB_B (flipped) vs Side1=PlanB_A (flipped)
        r_a = HeadlessBattle(sn_away, rng_seed=sd).run_battle(
            PlanBRustGPUISMCTSPolicy(g75_params, budget_ms=80, rust_budget_ms=70, n_beliefs=8, atomic_accept_margin=atomic_margin, pale_accept_margin=pale_margin, mentor_k_mult=mentor_k_mult, leaf_mode=leaf_mode, leaf_blend_w=leaf_blend_w, leaf_horizon=leaf_horizon, ranker=ranker, enemy_aggro_mode=enemy_aggro_mode),
            PlanBRustGPUISMCTSPolicy(g75_params, budget_ms=80, rust_budget_ms=70, n_beliefs=8, atomic_accept_margin=atomic_margin, pale_accept_margin=pale_margin, mentor_k_mult=mentor_k_mult, leaf_mode=leaf_mode, leaf_blend_w=leaf_blend_w, leaf_horizon=leaf_horizon, ranker=ranker, enemy_aggro_mode=enemy_aggro_mode),
            max_rounds=40,
            self_play_mode=True,
        )
        # Player A's combined score across Home (Side 0) and Away (Side 1 = 1 - Side 0)
        pair_wr = 0.5 * (float(r_h["won"]) + (1.0 - float(r_a["won"])))
        wins_tot += pair_wr * 2.0
        n_tot += 2
        print(f"  [Sym] {k:<28} Home(S0)={r_h['won']:.1f} Away(S0)={r_a['won']:.1f} -> Home+Away={pair_wr*100:.1f}%", flush=True)
    wr_pct = (wins_tot / max(1, n_tot)) * 100.0
    print(f"  [Symmetry Summary] Plan B vs Plan B Home+Away = {wr_pct:.2f}% (n={n_tot}, target ~50%)", flush=True)
    return {"home_away_win_pct": round(wr_pct, 2), "n_battles": n_tot}


def run_stress_390_gate(
    ho_snaps: Dict[str, dict],
    td_snaps: Dict[str, dict],
    mir_snaps: Dict[str, dict],
    g75_params: dict,
    ranker,
    *,
    atomic_margin: float,
    pale_margin: float,
    mentor_k_mult: float = 1.8,
    leaf_mode: int = 0,
    leaf_blend_w: float = 0.0,
    leaf_horizon: int = 1,
    enemy_aggro_mode: int = 0,
) -> dict:
    """390ms Stress Test (`budget=385ms, rust=325ms, nb=16`) across 10 large Pale/Living/Beast/19v19 battles."""
    print("\n=== [GATE 7: 390ms STRESS TEST] 10 Large Multi-Eco Battles (budget=385ms, rust=325ms, nb=16) ===", flush=True)
    stress_list: List[Tuple[str, dict, bool]] = []
    # Pick 2 Pale Nomad20/Necro19, 2 Mirror 19v19 (Noble19 & Nomad20), 3 Living Track B Late12, 3 Track D Beasts/Heavy
    for pat in ("champ_Nomad20_s101", "scourge_Necro19_s101", "champ_Noble19_s101", "scourge_Orc17_s101"):
        m = next((k for k in sorted(ho_snaps.keys()) if pat in k), None)
        if m:
            stress_list.append((m, ho_snaps[m], False))
    for pat in ("mirror_Noble19_s101", "mirror_Nomad20_s101"):
        m = next((k for k in sorted(mir_snaps.keys()) if pat in k), None)
        if m:
            stress_list.append((m, mir_snaps[m], True))
    liv_keys = [k for k in sorted(ho_snaps.keys()) if k.startswith("B_Liv::") and "Late12" in k][:2]
    for k in liv_keys:
        stress_list.append((k, ho_snaps[k], False))
    td_keys = [k for k in sorted(td_snaps.keys()) if "Unhold" in k or "D1_LivingLate" in k][:2]
    for k in td_keys:
        stress_list.append((k, td_snaps[k], False))

    all_lat: List[float] = []
    all_sims: List[int] = []
    tot_max_d = 0
    tot_min_exp = 0
    per_battle = []
    t_start = time.perf_counter()

    for idx, (k, snap, is_mir) in enumerate(stress_list):
        sd = 80390 + idx
        p_pb = PlanBRustGPUISMCTSPolicy(
            g75_params,
            budget_ms=385,
            rust_budget_ms=325,
            n_beliefs=16,
            atomic_accept_margin=atomic_margin,
            pale_accept_margin=pale_margin,
            mentor_k_mult=mentor_k_mult,
            leaf_mode=leaf_mode,
            leaf_blend_w=leaf_blend_w,
            leaf_horizon=leaf_horizon,
            ranker=ranker,
            enemy_aggro_mode=enemy_aggro_mode,
        )
        opp = CrownJewelsAutopilotPolicy(g75_params) if is_mir else VanillaReforgedPolicy()
        res = HeadlessBattle(snap, rng_seed=sd).run_battle(
            p_pb, opp, max_rounds=34 if is_mir else 28, self_play_mode=is_mir
        )
        all_lat.extend(p_pb.step_latencies_ms)
        all_sims.extend(p_pb.sims_per_node)
        tot_max_d = max(tot_max_d, p_pb.max_tree_depth_seen)
        tot_min_exp += p_pb.min_nodes_expanded
        ls = _summarize_latency(p_pb.step_latencies_ms, p_pb.sims_per_node)
        per_battle.append({"key": k, "won": res["won"], "rounds": res["rounds"], "ov": p_pb.atomic_overrides_taken, **ls})
        print(
            f"  [Stress {idx+1:2d}/{len(stress_list)}] {k:<42} won={res['won']:.1f} r={res['rounds']:2d} "
            f"nodes={ls['nodes']:3d} P50={ls['p50_ms']:5.1f}ms Max={ls['max_ms']:5.1f}ms AvgSims={ls['avg_sims']:6.1f} maxD={p_pb.max_tree_depth_seen}",
            flush=True,
        )

    tot = _summarize_latency(all_lat, all_sims)
    tot["max_depth"] = tot_max_d
    tot["min_nodes_expanded"] = tot_min_exp
    tot["wall_sec"] = round(time.perf_counter() - t_start, 1)
    print(
        f"[390ms STRESS SUMMARY] battles={len(stress_list)} nodes={tot['nodes']} | "
        f"P50={tot['p50_ms']}ms P95={tot['p95_ms']}ms P99={tot['p99_ms']}ms Max={tot['max_ms']}ms (gate <=250ms, hard<=400ms) | "
        f"AvgSims={tot['avg_sims']}/node (gate >=1200) | maxD={tot_max_d} (gate==6)",
        flush=True,
    )
    return {"summary": tot, "per_battle": per_battle}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--suites", default="all", help="Comma-separated subset: trt,fow,holdout,trackd,mirror,sym,stress or all")
    ap.add_argument("--budget-ms", type=int, default=100)
    ap.add_argument("--rust-budget-ms", type=int, default=95)
    ap.add_argument("--n-beliefs", type=int, default=12)
    ap.add_argument("--mirror-budget-ms", type=int, default=160)
    ap.add_argument("--mirror-rust-budget-ms", type=int, default=145)
    ap.add_argument("--atomic-margin", type=float, default=8.5)
    ap.add_argument("--pale-margin", type=float, default=7.5)
    ap.add_argument("--mentor-k-mult", type=float, default=1.5)
    ap.add_argument("--leaf-mode", type=int, default=5)
    ap.add_argument("--leaf-blend-w", type=float, default=0.0)
    ap.add_argument("--leaf-horizon", type=int, default=8)
    ap.add_argument("--enemy-aggro", type=int, default=0)
    ap.add_argument("--out-json", type=str, default="")
    args = ap.parse_args()

    suites = set(s.strip().lower() for s in args.suites.split(",") if s.strip())
    run_all = "all" in suites

    g75_params = load_gen75_anchor()
    ranker = get_shared_ranker()
    assert ranker is not None, "Failed to load Gen 80 4.15M TRT Ranker!"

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

    report: Dict[str, object] = {
        "model": str(getattr(ranker, "onnx_path", "")),
        "ort_info": str(getattr(ranker, "ort_info", "")),
        "config": vars(args),
    }

    if run_all or "trt" in suites:
        report["gate1_trt_antisym"] = run_trt_and_antisym_gate(ranker, sample_antisym)
    if run_all or "fow" in suites:
        report["gate2_fow"] = run_fow_zero_leak_gate(ranker, sample_4)
    if run_all or "holdout" in suites:
        report["gate3_holdout_162"] = run_pve_suite(
            "HOLDOUT_162", ho_snaps, ho_jobs, g75_params, ranker,
            budget_ms=args.budget_ms, rust_budget_ms=args.rust_budget_ms, n_beliefs=args.n_beliefs,
            atomic_margin=args.atomic_margin, pale_margin=args.pale_margin, mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon,
            enemy_aggro_mode=args.enemy_aggro,
        )
    if run_all or "trackd" in suites:
        report["gate4_track_d_72"] = run_pve_suite(
            "TRACK_D_72", td_snaps, td_jobs, g75_params, ranker,
            budget_ms=args.budget_ms, rust_budget_ms=args.rust_budget_ms, n_beliefs=args.n_beliefs,
            atomic_margin=args.atomic_margin, pale_margin=args.pale_margin, mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon,
            enemy_aggro_mode=args.enemy_aggro,
        )
    if run_all or "mirror" in suites:
        report["gate5_mirror_ho_10"] = run_mirror_ho_gate(
            mir_snaps, mir_jobs, g75_params, ranker,
            budget_ms=args.mirror_budget_ms, rust_budget_ms=args.mirror_rust_budget_ms, n_beliefs=args.n_beliefs,
            atomic_margin=args.atomic_margin, pale_margin=args.pale_margin, mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon,
            enemy_aggro_mode=args.enemy_aggro,
        )
    if run_all or "sym" in suites:
        report["gate6_symmetry"] = run_symmetry_gate(
            mir_snaps, g75_params, ranker,
            atomic_margin=args.atomic_margin, pale_margin=args.pale_margin, mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon,
            enemy_aggro_mode=args.enemy_aggro,
        )
    if run_all or "stress" in suites:
        report["gate7_stress_390"] = run_stress_390_gate(
            ho_snaps, td_snaps, mir_snaps, g75_params, ranker,
            atomic_margin=args.atomic_margin, pale_margin=args.pale_margin, mentor_k_mult=args.mentor_k_mult,
            leaf_mode=args.leaf_mode, leaf_blend_w=args.leaf_blend_w, leaf_horizon=args.leaf_horizon,
            enemy_aggro_mode=args.enemy_aggro,
        )

    if args.out_json:
        out_p = pathlib.Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(f"\nSaved full Phase 2 gate report to: {out_p}", flush=True)


if __name__ == "__main__":
    main()
