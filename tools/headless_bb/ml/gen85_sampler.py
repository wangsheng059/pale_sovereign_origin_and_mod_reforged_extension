#!/usr/bin/env python3
"""Gen 85 Stage 2 & Stage 3 Lockless 10x Sampling Driver (`gen85_sampler.py`).

Strict Single-GPU-Process Isolation: NEVER imports PyTorch!
Uses ONLY `headless_bb_rs` (24-core Rayon + dedicated 1-thread `GpuBatcher` TensorRT FP16) +
async background `.zbin` compression & disk writer.

Modes:
  1. `--bench-ab`: Stage 2 A/B/C Speedup & Equivalence Micro-Benchmark:
       - Baseline (`generate_afterstate_dataset_bytes`, legacy Gen 84 path)
       - Layer A  (`g85_generate_afterstate_bytes`, `accel_mode=1`, lossless)
       - Layer A+B (`g85_generate_afterstate_bytes`, `accel_mode=2`, NN Stage A + SH + 3R dual-head leaf truncation)
  2. `--gen-val`: Generate 100% pure 32-round true-terminal `val_crn64_g85.zbin` (ZERO truncation!)
  3. `--gen-ei`:  Fast multi-shard `.zbin v5` generation with async compression & disk writes.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import pathlib
import sys
import time
import zlib
from typing import Dict, List, Optional, Tuple

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def _find_ort_dll() -> Optional[str]:
    try:
        import onnxruntime as _ort

        p = pathlib.Path(_ort.__file__).resolve().parent / "capi" / "onnxruntime.dll"
        if p.exists():
            return str(p)
    except Exception:
        pass
    return None


def _load_protected_md5s_g85() -> set:
    from tools.headless_bb.ml.train_gen84 import _load_protected_md5s, _map_md5_from_snap_or_live

    md5s = _load_protected_md5s()
    for fn in (
        "snapshots_dev_gen85.json",
        "snapshots_blind_cross_origin_gen85.json",
    ):
        p = DATA_DIR / fn
        if p.exists():
            raw = json.loads(p.read_text("utf-8"))
            snaps = raw.get("snapshots", raw)
            if isinstance(snaps, dict):
                for s in snaps.values():
                    if isinstance(s, dict):
                        md5s.add(_map_md5_from_snap_or_live(s))
    return md5s


def load_gen85_real_train_pool(
    extra_oversample_keys_json: Optional[pathlib.Path] = None,
    telemetry_clean_json: Optional[pathlib.Path] = None,
) -> Tuple[List[str], Dict[str, int]]:
    """Build zero-leakage Gen 85 training snapshot pool (Gen 85 + Gen 84 + Gen 83 train + Track B + Telemetry)."""
    from tools.headless_bb.ml.train_gen84 import (
        _is_orc_or_undead_snap,
        _map_md5_from_snap_or_live,
        load_gen84_real_train_pool,
    )

    protected = _load_protected_md5s_g85()
    base_pool, stats = load_gen84_real_train_pool(telemetry_clean_json=telemetry_clean_json)
    pool: List[str] = []
    # Re-filter base_pool against Gen 85 protected sets as well
    for s_str in base_pool:
        try:
            obj = json.loads(s_str)
            if _map_md5_from_snap_or_live(obj) in protected:
                continue
        except Exception:
            continue
        pool.append(s_str)

    # Add Gen 85 Bannerman-verified training snapshots (2x weight for Gen 85 Bannerman rosters!)
    g85_tr = DATA_DIR / "snapshots_train_gen85.json"
    n_g85 = 0
    if g85_tr.exists():
        raw = json.loads(g85_tr.read_text("utf-8")).get("snapshots", {})
        for k, s in sorted(raw.items()):
            if _map_md5_from_snap_or_live(s) in protected:
                continue
            s_str = json.dumps(s, separators=(",", ":"))
            pool.append(s_str)
            n_g85 += 1
            if _is_orc_or_undead_snap(k, s):
                pool.append(s_str)
                n_g85 += 1

    # Optional EI-3/EI-4 hard-formation oversampling (strictly by enemy_family/origin from TRAIN pool, NEVER Dev maps!)
    n_over = 0
    if extra_oversample_keys_json and extra_oversample_keys_json.exists():
        cfg = json.loads(extra_oversample_keys_json.read_text("utf-8"))
        hot_origins = set(cfg.get("hot_origins", []))
        hot_fams = set(cfg.get("hot_families", []))
        if hot_origins or hot_fams:
            extra_list: List[str] = []
            for s_str in pool:
                try:
                    o = json.loads(s_str)
                except Exception:
                    continue
                if o.get("origin") in hot_origins or o.get("enemy_family") in hot_fams:
                    extra_list.append(s_str)
            pool.extend(extra_list[: max(64, len(pool) // 3)])
            n_over = min(len(extra_list), max(64, len(pool) // 3))

    stats["g85_train_added"] = n_g85
    stats["hard_oversample_added"] = n_over
    stats["total_pool"] = len(pool)
    return pool, stats


def _load_models(onnx_path: str, head_path: str, ebc_path: str, use_trt: bool = True) -> None:
    if ebc_path and pathlib.Path(ebc_path).exists():
        msg = rs.ebc_load_model(str(ebc_path))
        print(f"[G85Sampler] Enemy BC loaded: {msg}", flush=True)
    elif ebc_path == "CLEAR":
        rs.ebc_clear_model()
        print("[G85Sampler] Enemy BC explicitly cleared.", flush=True)

    if onnx_path and pathlib.Path(onnx_path).exists():
        dll = _find_ort_dll()
        msg = rs.ort_load_models_ext(None, None, str(onnx_path), dll, True, bool(use_trt))
        print(f"[G85Sampler] ORT loaded: {msg}", flush=True)
        if head_path and pathlib.Path(head_path).exists():
            hmsg = rs.ort_load_afterstate_head(str(head_path))
            print(f"[G85Sampler] Head loaded: {hmsg}", flush=True)


def _unpack_quick_stats(raw_bytes: bytes) -> Dict[str, float]:
    """Quickly decode v5 `.zbin` raw bytes (uncompressed) to inspect mean Q_sym, pi[0], and pve_aux."""
    from tools.headless_bb.ml.ranker_net import unpack_afterstate_binary

    recs = unpack_afterstate_binary(raw_bytes)
    if not recs:
        return {"n": 0}
    q0s, qms, pi0s, pwins = [], [], [], []
    for r in recs:
        qs = np.asarray(r.get("q_sym", r["q"]), dtype=np.float32)
        pi = np.asarray(r["pi"], dtype=np.float32)
        if len(qs) > 0:
            q0s.append(float(qs[0]))
            qms.append(float(np.max(qs)))
        if len(pi) > 0:
            pi0s.append(float(pi[0]))
        pa = r.get("pve_aux")
        if pa is not None and len(pa) > 0:
            pwins.append(float(np.mean(np.asarray(pa, dtype=np.float32)[:, 0])))
    return {
        "n": len(recs),
        "mean_q0": round(float(np.mean(q0s)), 2) if q0s else 0.0,
        "mean_qmax": round(float(np.mean(qms)), 2) if qms else 0.0,
        "mean_pi0": round(float(np.mean(pi0s)), 4) if pi0s else 0.0,
        "mean_pwin": round(float(np.mean(pwins)), 4) if pwins else 0.0,
    }


def _compress_and_write(raw_bytes: bytes, out_path: pathlib.Path, level: int = 1) -> Tuple[str, int, float]:
    t0 = time.perf_counter()
    comp = zlib.compress(raw_bytes, level=level)
    out_path.write_bytes(comp)
    return str(out_path), len(comp), time.perf_counter() - t0


def run_bench_ab(args) -> None:
    pool, stats = load_gen85_real_train_pool()
    print(f"[Bench-AB] Real pool loaded: {stats}", flush=True)
    _load_models(args.onnx, args.head, args.enemy_bc, use_trt=True)

    n_snap = min(args.n_snap_use, len(pool))
    n_proc = args.n_procgen
    nodes_pb = args.nodes_per_battle
    snaps_slice = pool[:n_snap]
    n_cached = rs.g85_cache_train_snapshots(snaps_slice, 850000)
    print(f"[Bench-AB] Cached {n_cached} snapshots in Rust memory.", flush=True)

    # Warm up GPU TRT FP16 engine once so timing reflects steady-state sampling
    _ = rs.g85_generate_afterstate_bytes(4, 0, 4, 4, 2, 4, 8, 12, 20.0, 0.18, 859999, 260.0, 0.80, 3, 0.50)

    # 1. Baseline (EXACT Gen 84 EI-1/EI-2 legacy config: n_screen=4, n_refine=12, n_tight=32, v6r_blend=0.45,
    #    dagger_prob=0.45, leaf_horizon=6, mcts_sims=20, uncached JSON parse + mutex ORT!)
    t0 = time.perf_counter()
    raw_base, n_base, scan_base = rs.generate_afterstate_dataset_bytes(
        snaps_slice,
        n_proc,
        nodes_pb,
        4,     # n_screen
        12,    # n_refine
        8.0,   # hard_delta
        0.22,  # quiet_keep_prob
        851001,
        True,  # adv_hvt_min
        245.0, # q_abs_max
        5,     # eco_mode=5
        32,    # n_tight
        0.45,  # v6r_blend_w
        0.45,  # dagger_prob
        6,     # leaf_horizon_r
        20,    # mcts_sims
    )
    dt_base = time.perf_counter() - t0
    nps_base = n_base / max(dt_base, 1e-6)
    st_base = _unpack_quick_stats(bytes(raw_base))
    print(f"[Baseline Gen84] recs={n_base} scanned={scan_base} time={dt_base:.2f}s rate={nps_base:.2f} nodes/s stats={st_base}", flush=True)

    # 2. Layer A ONLY (lossless engine upgrade: GpuBatcher + cached snaps + lazy post_states + meta-only cand_feats,
    #    matching Gen 84's 4/12/32 rollout schedule & 6R truncation budget without NN Stage A pruning!)
    t0 = time.perf_counter()
    raw_la, n_la, scan_la, rs_la = rs.g85_generate_afterstate_bytes(
        n_snap, 0, n_proc, nodes_pb,
        1,     # accel_mode=1 (Layer A lossless)
        4, 12, 32,
        8.0, 0.22,
        851001, 245.0,
        0.45, 6, 0.45,
    )
    dt_la = time.perf_counter() - t0
    nps_la = n_la / max(dt_la, 1e-6)
    st_la = _unpack_quick_stats(bytes(raw_la))
    spd_la = nps_la / max(nps_base, 1e-6)
    print(f"[Layer A Lossless] recs={n_la} scanned={scan_la} time={dt_la:.2f}s (rs={rs_la:.2f}s) rate={nps_la:.2f} nodes/s speedup={spd_la:.2f}x stats={st_la}", flush=True)

    # 3. Layer A + B (NN Stage A instant screen + Successive Halving Top-12->6->3 + 80% 3R dual-head leaf truncation)
    t0 = time.perf_counter()
    raw_lab, n_lab, scan_lab, rs_lab = rs.g85_generate_afterstate_bytes(
        n_snap, 0, n_proc, nodes_pb,
        2,     # accel_mode=2 (Layer A+B)
        args.n_screen, args.n_refine, args.n_tight,
        8.0, 0.22,
        851001, 245.0,
        args.trunc_prob, args.trunc_rounds, 0.45,
    )
    dt_lab = time.perf_counter() - t0
    nps_lab = n_lab / max(dt_lab, 1e-6)
    st_lab = _unpack_quick_stats(bytes(raw_lab))
    spd_lab = nps_lab / max(nps_base, 1e-6)
    print(f"[Layer A+B Full] recs={n_lab} scanned={scan_lab} time={dt_lab:.2f}s (rs={rs_lab:.2f}s) rate={nps_lab:.2f} nodes/s speedup={spd_lab:.2f}x stats={st_lab}", flush=True)

    report = {
        "n_snap_use": n_snap,
        "n_procgen": n_proc,
        "nodes_per_battle": nodes_pb,
        "baseline": {"recs": n_base, "scanned": scan_base, "sec": round(dt_base, 3), "nodes_per_sec": round(nps_base, 2), "stats": st_base},
        "layer_a": {"recs": n_la, "scanned": scan_la, "sec": round(dt_la, 3), "nodes_per_sec": round(nps_la, 2), "speedup": round(spd_la, 2), "stats": st_la},
        "layer_ab": {"recs": n_lab, "scanned": scan_lab, "sec": round(dt_lab, 3), "nodes_per_sec": round(nps_lab, 2), "speedup": round(spd_lab, 2), "trunc_prob": args.trunc_prob, "stats": st_lab},
    }
    if args.out_report:
        p = pathlib.Path(args.out_report)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(f"[Bench-AB] Report saved -> {p}", flush=True)


def run_gen_val(args) -> None:
    """Generate 100% pure 32-round true-terminal `val_crn64_g85.zbin` (ZERO truncation!)."""
    out_path = pathlib.Path(args.out_val)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    dev96 = DATA_DIR / "snapshots_dev_gen85.json"
    assert dev96.exists(), f"Missing {dev96}"
    dev_snaps = [json.dumps(s, separators=(",", ":")) for _, s in sorted(json.loads(dev96.read_text("utf-8"))["snapshots"].items())]
    _load_models("", "", args.enemy_bc, use_trt=False)  # Pure CPU 32R ground-truth teacher, ZERO NN truncation!
    n_cached = rs.g85_cache_train_snapshots(dev_snaps, 859000)
    print(f"[Gen-Val] Generating 100% PURE 32R true-terminal val_crn64_g85 (cached={n_cached}, trunc_prob=0.0)...", flush=True)
    t0 = time.perf_counter()
    raw_bytes, n_recs, n_scan, rs_sec = rs.g85_generate_afterstate_bytes(
        len(dev_snaps), 0, args.val_procgen, args.nodes_per_battle,
        1,       # accel_mode=1 (NO NN screening, NO truncation!)
        0, 64, 64,  # Pure 64-CRN true terminal!
        0.0, 1.0,   # Keep ALL nodes unbiased!
        args.seed_base, 0.0,
        0.0, 32, 0.0,  # trunc_prob=0.0, dagger_prob=0.0
    )
    comp_path, comp_sz, dt_c = _compress_and_write(bytes(raw_bytes), out_path, level=3)
    dt = time.perf_counter() - t0
    st = _unpack_quick_stats(bytes(raw_bytes))
    print(
        f"[Gen-Val] DONE: recs={n_recs} scanned={n_scan} total={dt:.1f}s (rs={rs_sec:.1f}s, zlib={dt_c:.1f}s) "
        f"size={comp_sz/1e6:.2f}MB stats={st} -> {comp_path}",
        flush=True,
    )


def run_gen_ei(args) -> None:
    """Fast multi-shard `.zbin v5` generation using Layer A+B + async background zlib/disk writer."""
    out_dir = pathlib.Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    pool, stats = load_gen85_real_train_pool(
        extra_oversample_keys_json=pathlib.Path(args.oversample_cfg) if args.oversample_cfg else None,
        telemetry_clean_json=pathlib.Path(args.telemetry_clean) if args.telemetry_clean else None,
    )
    print(f"[Gen-EI] Pool stats: {stats}", flush=True)
    _load_models(args.onnx, args.head, args.enemy_bc, use_trt=True)
    n_cached = rs.g85_cache_train_snapshots(pool, args.seed_base)
    print(f"[Gen-EI] Cached {n_cached} snapshots in Rust memory. Target shards={args.n_shards} (target_nodes={args.target_nodes})", flush=True)

    # Warm up TRT FP16 engine
    if args.onnx and pathlib.Path(args.onnx).exists():
        _ = rs.g85_generate_afterstate_bytes(4, 0, 4, 4, args.accel_mode, 4, 8, 12, 20.0, 0.18, args.seed_base + 99999, 260.0, args.trunc_prob, args.trunc_rounds, args.dagger_prob)

    tot_nodes = 0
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
            t0 = time.perf_counter()
            raw_b, n_recs, n_scan, rs_sec = rs.g85_generate_afterstate_bytes(
                args.n_snap_use, off, args.n_procgen, args.nodes_per_battle,
                args.accel_mode,
                args.n_screen, args.n_refine, args.n_tight,
                args.hard_delta, args.quiet_keep_prob,
                sd, args.q_abs_max,
                args.trunc_prob, args.trunc_rounds, args.dagger_prob,
            )
            dt_s = time.perf_counter() - t0
            tot_nodes += n_recs
            # Keep max 2 pending async writes to cap host RAM cleanly
            while len(futs) >= 2:
                fp, sz, dt_w = futs.pop(0).result()
                print(f"    [async-io] flushed {pathlib.Path(fp).name} ({sz/1e6:.2f}MB, zlib={dt_w:.2f}s)", flush=True)
            futs.append(io_pool.submit(_compress_and_write, bytes(raw_b), sh_path, 1))
            elapsed = time.perf_counter() - t_all
            rate = tot_nodes / max(elapsed, 1e-6)
            print(
                f"  [shard {si+1}/{args.n_shards}] recs={n_recs} scanned={n_scan} rs={rs_sec:.1f}s "
                f"tot_nodes={tot_nodes} agg_rate={rate:.1f} nodes/s",
                flush=True,
            )
            if args.target_nodes > 0 and tot_nodes >= args.target_nodes:
                print(f"[Gen-EI] Reached target_nodes={args.target_nodes} (actual={tot_nodes}), stopping early!", flush=True)
                break
        for fut in futs:
            fp, sz, dt_w = fut.result()
            print(f"    [async-io] flushed {pathlib.Path(fp).name} ({sz/1e6:.2f}MB, zlib={dt_w:.2f}s)", flush=True)

    wall = time.perf_counter() - t_all
    print(
        f"[Gen-EI] COMPLETE: tot_nodes={tot_nodes} wall={wall:.1f}s avg_rate={tot_nodes/max(wall,1e-6):.1f} nodes/s -> {out_dir}",
        flush=True,
    )


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bench-ab", action="store_true")
    ap.add_argument("--gen-val", action="store_true")
    ap.add_argument("--gen-ei", action="store_true")
    ap.add_argument("--onnx", default=str(DATA_DIR / "gen84_afterstate_10m.onnx"))
    ap.add_argument("--head", default=str(DATA_DIR / "gen84_afterstate_head.bin"))
    ap.add_argument("--enemy-bc", default=str(DATA_DIR / "enemy_bc_v1.bin"))
    ap.add_argument("--out-dir", default=str(DATA_DIR / "_tmp_g85_ei1_shards"))
    ap.add_argument("--out-val", default=str(DATA_DIR / "_tmp_g85_val" / "val_crn64_g85.zbin"))
    ap.add_argument("--out-report", default="")
    ap.add_argument("--oversample-cfg", default="")
    ap.add_argument("--telemetry-clean", default="")
    ap.add_argument("--n-shards", type=int, default=20)
    ap.add_argument("--target-nodes", type=int, default=0)
    ap.add_argument("--n-snap-use", type=int, default=160)
    ap.add_argument("--n-procgen", type=int, default=160)
    ap.add_argument("--val-procgen", type=int, default=48)
    ap.add_argument("--nodes-per-battle", type=int, default=12)
    ap.add_argument("--accel-mode", type=int, default=2)
    ap.add_argument("--n-screen", type=int, default=4)
    ap.add_argument("--n-refine", type=int, default=8)
    ap.add_argument("--n-tight", type=int, default=16)
    ap.add_argument("--hard-delta", type=float, default=20.0)
    ap.add_argument("--quiet-keep-prob", type=float, default=0.18)
    ap.add_argument("--q-abs-max", type=float, default=260.0)
    ap.add_argument("--trunc-prob", type=float, default=0.80)
    ap.add_argument("--trunc-rounds", type=int, default=3)
    ap.add_argument("--dagger-prob", type=float, default=0.55)
    ap.add_argument("--seed-base", type=int, default=851001)
    ap.add_argument("--overwrite", action="store_true")
    args = ap.parse_args()

    if args.bench_ab:
        run_bench_ab(args)
    elif args.gen_val:
        run_gen_val(args)
    elif args.gen_ei:
        run_gen_ei(args)
    else:
        ap.error("Specify one of --bench-ab, --gen-val, or --gen-ei")


if __name__ == "__main__":
    main()
