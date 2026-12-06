#!/usr/bin/env python3
"""Gen 82 Phase 1 (EI-1) & Phase 2 (EI-2): K=24 MCTS Trajectory `.zbin v3` DataGen
and ~9M (`8.87M`) Unified Single-Track 1B `HexAfterstateNetGen82` Training & ONNX Export.

Implements all specifications in `Gen 82方案.md`:
  1. `.zbin v3` (`ZB82`, version=4, `F_ENT=46`) storing sharpened MCTS search visit policy `pi_mcts`,
     MCTS root value `v_root`, exact Paired-CRN `q_out / se_out`, and independent 34R terminal `z_sym`.
  2. Promoted Phase 0.2 Gen 82 Plan A base (`gen82_living_tactics=true`) + Value-Leaf teacher
     (`gen81_afterstate_4m` in EI-1; `gen82_ei1_9m` in EI-2 with configurable `H_cut`) + Ironman `Q_sym`.
  3. `eco_mode=4` covering `procgen.rs` Ghost 6-branch (`p_style=10`), `Peasant16`, `GladElite12`,
     and MD5-isolated `live_telemetry_clean.json`, enforcing `40% Pure-Living PvE / 35% Pale PvE /
     25% Self-Play Mirror` and `>= 40%` real battle snapshots (`Player 1 TEST 1` retired).
  4. 100% pure 34-round real terminal validation set `val_crn64_g82.zbin` (`n_screen=0, v6r_blend=0, mcts_sims=0`).
  5. Single-track `1B` `HexAfterstateNetGen82` (`d_model=320, n_heads=8, n_layers=6, d_ff=1280, f_ent=46`)
     jointly trained with `pi_mcts` KL loss + SNR Top-rank focal pairwise loss + 4-ecosystem balanced
     Huber value loss on `tanh((0.5 * V_root + 0.5 * Z_sym) / 175.0)` + `1B` symmetric distillation.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import gc
import json
import math
import pathlib
import queue
import sys
import threading
import time
import zlib
from typing import Dict, List, Optional, Tuple

import numpy as np
import torch
import torch.nn.functional as F

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.bench_crn_search import _load_track_splits
from tools.headless_bb.ml.ranker_net import (
    F_CAND,
    F_ENT,
    F_GLOBAL,
    Gen79AfterstateInference,
    HexAfterstateNetGen82,
    build_gen82_afterstate_9m,
    export_afterstate_gen79_to_onnx,
    reconstruct_pair_from_compact,
    swap_perspective_tensors,
    unpack_afterstate_binary,
)

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
DEFAULT_SHARD_DIR = DATA_DIR / "_tmp_g82_ei1_shards"
VALUE_SCALE = 175.0
SOFTMAX_TAU = 13.0
PAIR_MIN_DQ = 6.0
PAIR_MIN_SNR_Z = 0.75
SE_FLOOR = 4.0
CONTESTED_Q_MAX = 165.0
EARLY_ROUND_GLOB_MAX = 6.5 / 15.0  # R1-R6 (`glob[0] = min(1.5, round / 15.0)`)


def load_gen82_real_train_pool(
    telemetry_clean_json: Optional[pathlib.Path] = None,
) -> Tuple[List[str], Dict[str, int]]:
    """Load strictly Train-only real snapshots (`s606..s1010`) + MD5-isolated `live_telemetry_clean.json`!
    Guarantees `>= 42%` (`>= 40%` floor) real snapshots per 1,000-job shard and exact net ecosystem ratio:
      ~40% Pure-Living PvE / ~35% Pale+Ghost PvE / ~25% Self-Play Mirror (`Player 1` strictly retired!).
    """
    tr_seeds = {"606", "707", "808", "909", "1010"}
    bad_seeds = ("_s101_", "_s202_", "_s303_", "_s404_", "_s505_")

    def _check_clean(k: str) -> None:
        kl = k.lower()
        assert "player1" not in kl and not kl.startswith("p1_"), f"RETIRED PLAYER 1 LEAKED: {k}"
        for bs in bad_seeds:
            assert bs not in k, f"HOLDOUT LEAKAGE BLOCKED: {k}"
        assert "blind" not in kl and "track_d" not in kl, f"EVAL LEAKAGE BLOCKED: {k}"

    all_snaps, (a_tr, _b_tr_retired, c_tr), _ = _load_track_splits()
    pale_a_jsons: List[str] = []
    for k in sorted(a_tr):
        _check_clean(k)
        pale_a_jsons.append(json.dumps(all_snaps[k], separators=(",", ":")))

    pale_c_jsons: List[str] = []
    for k in sorted(c_tr):
        _check_clean(k)
        pale_c_jsons.append(json.dumps(all_snaps[k], separators=(",", ":")))

    multi_v3_raw = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text(encoding="utf-8"))
    multi_v3 = multi_v3_raw.get("snapshots", multi_v3_raw)
    mirror_jsons: List[str] = []
    for k in sorted(multi_v3.keys()):
        if not k.startswith("mirror_"):
            continue
        if not any(f"_s{s}_" in k or k.endswith(f"_s{s}") for s in tr_seeds):
            continue
        _check_clean(k)
        mirror_jsons.append(json.dumps(multi_v3[k], separators=(",", ":")))

    liv_b_path = DATA_DIR / "snapshots_living_track_b_v1.json"
    assert liv_b_path.exists(), f"Missing Living Track B dataset: {liv_b_path}"
    liv_b_raw = json.loads(liv_b_path.read_text(encoding="utf-8"))
    liv_b = liv_b_raw.get("snapshots", liv_b_raw)
    liv_b_jsons: List[str] = []
    for k in sorted(liv_b.keys()):
        if not any(f"_s{s}_" in k or k.endswith(f"_s{s}") for s in tr_seeds):
            continue
        _check_clean(k)
        liv_b_jsons.append(json.dumps(liv_b[k], separators=(",", ":")))

    # Load MD5-isolated live telemetry states (`import_live_telemetry.py`)
    telem_pale: List[str] = []
    telem_liv: List[str] = []
    telem_mir: List[str] = []
    t_path = telemetry_clean_json or (DATA_DIR / "live_telemetry_clean.json")
    if t_path.exists():
        traw = json.loads(t_path.read_text(encoding="utf-8"))
        t_recs = traw.get("records", []) if isinstance(traw, dict) else []
        # Deduplicate by `(map_md5, round)` so diverse mid-battle states enter trajectory starts cleanly
        seen_mr = set()
        for rec in t_recs:
            live = rec.get("live")
            if not isinstance(live, dict) or not isinstance(live.get("actors"), list):
                continue
            mr = (str(rec.get("map_md5", "")), int(rec.get("round", 0)))
            if mr in seen_mr:
                continue
            seen_mr.add(mr)
            live_c = dict(live)
            live_c["g82Living"] = True
            s_str = json.dumps(live_c, separators=(",", ":"))
            p_cnt = sum(1 for a in live_c["actors"] if int(a.get("side", 0)) == 0 and not bool(a.get("isSum", False)))
            e_cnt = sum(1 for a in live_c["actors"] if int(a.get("side", 0)) == 1 and not bool(a.get("isSum", False)))
            if p_cnt >= 14 and e_cnt >= 14:
                telem_mir.append(s_str)
            elif int(live_c.get("oath", 0)) > 0 or any(bool(a.get("isGhost", False)) for a in live_c["actors"]):
                telem_pale.append(s_str)
            else:
                telem_liv.append(s_str)

    assert len(pale_a_jsons) >= 60
    assert len(pale_c_jsons) >= 24
    assert len(liv_b_jsons) >= 50
    assert len(mirror_jsons) >= 5

    def _tile(lst: List[str], target: int) -> List[str]:
        out: List[str] = []
        while len(out) < target:
            out.extend(lst)
        return out[:target]

    pale_src = pale_a_jsons + pale_c_jsons + telem_pale[:24]
    liv_src = liv_b_jsons + telem_liv[:24]
    mir_src = mirror_jsons + telem_mir[:12]

    # 224 Pale + 144 Living + 56 Mirror = 424 Real jobs (42.4% >= 40% of 1,000-job shard -> exact 40/35/25 kept-node balance!)
    real_pool = (
        _tile(pale_a_jsons + telem_pale[:16], 164)
        + _tile(pale_c_jsons + telem_pale[16:24], 60)
        + _tile(liv_src, 144)
        + _tile(mir_src, 56)
    )
    meta = {
        "uniq_pale_a": len(pale_a_jsons),
        "uniq_pale_c": len(pale_c_jsons),
        "uniq_liv_b": len(liv_b_jsons),
        "uniq_mirror": len(mirror_jsons),
        "telem_pale": len(telem_pale),
        "telem_liv": len(telem_liv),
        "telem_mir": len(telem_mir),
        "telem_total": len(telem_pale) + len(telem_liv) + len(telem_mir),
        "pool_pale": 224,
        "pool_liv": 144,
        "pool_mirror": 56,
        "pool_total": len(real_pool),
        "n_pale_src": len(pale_src),
    }
    return real_pool, meta


def _summarize_shard_recs(recs: List[Dict[str, object]]) -> str:
    n = max(1, len(recs))
    eco = [0, 0, 0, 0]
    contested = 0
    r16 = 0
    k_sum = 0
    se_vals_all: List[float] = []
    for r in recs:
        e = int(r["eco_id"])
        if 0 <= e < 4:
            eco[e] += 1
        k_sum += int(r["k"])
        q0 = float(r["q"][0])
        if abs(q0) <= CONTESTED_Q_MAX:
            contested += 1
        pre_glob = r["states"][0][4]
        if float(pre_glob[0]) <= EARLY_ROUND_GLOB_MAX:
            r16 += 1
        se_arr = r.get("se")
        if se_arr is not None and len(se_arr) > 1:
            se_vals_all.extend(float(x) for x in se_arr[1:] if float(x) > 0.0)
    p_pale = 100.0 * eco[0] / n
    p_liv = 100.0 * (eco[1] + eco[2]) / n
    p_bst = 100.0 * eco[2] / n
    p_mir = 100.0 * eco[3] / n
    med_se = float(np.median(se_vals_all)) if se_vals_all else 0.0
    return (
        f"avgK={k_sum/n:.1f} eco[Pale={p_pale:.1f}% LivPvE={p_liv:.1f}%(Beast={p_bst:.1f}%) MirSP={p_mir:.1f}%] "
        f"contested={100.0*contested/n:.1f}% R1-6={100.0*r16/n:.1f}% medSE={med_se:.2f}"
    )


def generate_shards(args) -> Tuple[List[pathlib.Path], pathlib.Path, pathlib.Path]:
    shard_dir = pathlib.Path(args.shard_dir)
    shard_dir.mkdir(parents=True, exist_ok=True)
    val_dir = pathlib.Path(args.val_dir) if args.val_dir else shard_dir
    val_dir.mkdir(parents=True, exist_ok=True)

    real_pool, meta = load_gen82_real_train_pool(
        pathlib.Path(args.telemetry_json) if args.telemetry_json else None
    )
    real_pct = 100.0 * meta["pool_total"] / max(1, meta["pool_total"] + args.procgen_per_shard)
    assert real_pct >= 40.0, f"Real snapshot share {real_pct:.1f}% < 40.0% hard floor!"
    print(
        f"[DataGen Gen82] Unique Train real snaps: PaleA={meta['uniq_pale_a']} PaleC={meta['uniq_pale_c']} "
        f"LivingTrackB={meta['uniq_liv_b']} Mirror={meta['uniq_mirror']} "
        f"| IsolatedTelemetry={meta['telem_total']}(P={meta['telem_pale']},L={meta['telem_liv']},M={meta['telem_mir']}) "
        f"(Player1=RETIRED!)\n"
        f"  Per-shard jobs: Real={meta['pool_total']} ({real_pct:.1f}% >= 40%) + ProcGen(eco_mode=4, Ghost6+Peasant16+Glad12)={args.procgen_per_shard}\n"
        f"  K=24 MCTS Sampling: mcts_sims={args.mcts_sims} leaf_H={args.leaf_horizon} "
        f"screen={args.n_screen} -> clear={args.n_refine} / tight_top4={args.n_tight} | V_H_cv={args.v6r_blend:.2f} | DAgger={args.dagger_prob:.2f}",
        flush=True,
    )

    # Pure real-only Train snapshot slice (excluding mid-round telemetry) for 100% pure 34R validation sets!
    pure_train_pool, _ = load_gen82_real_train_pool(DATA_DIR / "_nonexistent_telem.json")
    val_snaps = pure_train_pool[::3]  # ~142 balanced real snapshots

    # 1. Unbiased `val_crn32_g82.zbin` (100% pure 34R real terminal: n_screen=0, v6r_blend=0.0, dagger=0.0, mcts_sims=0!)
    val32_path = val_dir / "val_crn32_g82.zbin"
    if not val32_path.exists() or args.regen_val:
        t0 = time.perf_counter()
        raw_v, n_kept, _ = rs.generate_afterstate_dataset_bytes(
            val_snaps,
            args.val_procgen,
            4,
            0,      # STRICT ZERO PRE-SCREENING
            32,     # Pure 32-CRN unbiased 34R evaluation across K<=24
            0.0,
            1.0,
            8299001,
            True,
            0.0,
            4,      # eco_mode=4 (Gen 82 Ghost6 + Peasant16 + GladElite12 + gen82_living_tactics=true)
            32,
            0.0,    # STRICT ZERO V_H BLEND
            0.0,    # STRICT ZERO DAGGER
            6,
            0,      # STRICT ZERO NN MCTS SIMS
        )
        comp = zlib.compress(raw_v, level=3)
        val32_path.write_bytes(comp)
        dt = time.perf_counter() - t0
        v_recs = unpack_afterstate_binary(raw_v)
        print(
            f"[Val CRN32_G82 Unbiased 34R] kept={n_kept} | zbin={len(comp)/1e6:.1f}MB ({dt:.1f}s) | "
            f"{_summarize_shard_recs(v_recs)}",
            flush=True,
        )
        del v_recs, raw_v

    # 2. Official Authoritative 100% Pure 34-Round Real Terminal `val_crn64_g82.zbin`!
    val64_path = val_dir / "val_crn64_g82.zbin"
    if not val64_path.exists() or args.regen_val:
        t0 = time.perf_counter()
        raw_v64, n_k64, _ = rs.generate_afterstate_dataset_bytes(
            val_snaps,
            180,
            4,
            0,      # STRICT ZERO PRE-SCREENING
            64,     # Pure 64-CRN real 34R terminal across all K<=24!
            0.0,
            1.0,
            8299777,
            True,
            0.0,
            4,      # eco_mode=4
            64,
            0.0,    # STRICT ZERO V_H BLEND
            0.0,    # STRICT ZERO DAGGER
            6,
            0,      # STRICT ZERO NN MCTS SIMS
        )
        comp64 = zlib.compress(raw_v64, level=3)
        val64_path.write_bytes(comp64)
        dt = time.perf_counter() - t0
        v64_recs = unpack_afterstate_binary(raw_v64)
        print(
            f"[Val CRN64_G82 Unbiased 34R] kept={n_k64} | zbin={len(comp64)/1e6:.1f}MB ({dt:.1f}s) | "
            f"{_summarize_shard_recs(v64_recs)}",
            flush=True,
        )
        del v64_recs, raw_v64

    # 3. Load Value-Leaf GPU Teacher ONLY AFTER unbiased 34R val sets are generated!
    shard_paths = [shard_dir / f"shard_{si:02d}.zbin" for si in range(args.n_shards)]
    need_gen = [si for si, sp in enumerate(shard_paths) if (not sp.exists()) or args.regen]
    if need_gen and (args.v6r_blend > 0.0 or args.dagger_prob > 0.0 or args.mcts_sims > 0):
        onnx_p = pathlib.Path(args.teacher_onnx)
        head_p = pathlib.Path(args.teacher_head)
        assert onnx_p.exists() and head_p.exists(), f"Missing teacher ONNX/head for MCTS Value-Leaf: {onnx_p}"
        t_ld = time.perf_counter()
        teacher_inf = Gen79AfterstateInference(onnx_path=onnx_p, head_path=head_p, prefer_trt=True)
        print(
            f"[Teacher GPU Ready] Loaded {onnx_p.name} + {head_p.name} in {time.perf_counter()-t_ld:.1f}s ({teacher_inf.ort_info})",
            flush=True,
        )

    # 4. Generate 48-60 `.zbin v3` (`ZB82` v4) MCTS Trajectory Shards (~350k-450k nodes)
    tot_kept = 0
    t_all = time.perf_counter()
    seed_base = int(args.seed_base)
    for si in need_gen:
        sp = shard_paths[si]
        t0 = time.perf_counter()
        seed_i = seed_base + si * 104729
        raw_b, n_kept, n_scan = rs.generate_afterstate_dataset_bytes(
            real_pool,
            args.procgen_per_shard,
            args.nodes_per_battle,
            args.n_screen,
            args.n_refine,
            args.hard_delta,
            args.quiet_keep,
            seed_i,
            True,
            CONTESTED_Q_MAX,
            4,  # eco_mode=4 (Gen 82 Plan A + Ghost 6-branch + Peasant16 + GladElite12, exact 40/35/25 mix!)
            args.n_tight,
            args.v6r_blend,
            args.dagger_prob,
            args.leaf_horizon,
            args.mcts_sims,
        )
        comp = zlib.compress(raw_b, level=2)
        sp.write_bytes(comp)
        dt = time.perf_counter() - t0
        tot_kept += n_kept
        summ = (
            _summarize_shard_recs(unpack_afterstate_binary(raw_b))
            if (si == need_gen[0] or si == need_gen[-1] or (si + 1) % 10 == 0)
            else ""
        )
        print(
            f"  [Shard {si+1:02d}/{args.n_shards:02d}] scan={n_scan:5d} kept={n_kept:5d} "
            f"({n_kept/max(dt,0.1):.1f} kept/s) | zbin={len(comp)/1e6:5.1f}MB | {dt:5.1f}s "
            f"| tot_new={tot_kept:,} el={(time.perf_counter()-t_all)/60.0:.1f}m {summ}",
            flush=True,
        )
        del raw_b
    return shard_paths, val32_path, val64_path


def collate_afterstate_microbatch_v3(
    recs: List[Dict[str, object]], device: torch.device
) -> Dict[str, torch.Tensor]:
    """Pack variable-K (`<=24`), variable-N (`<=64`), 46-dim `.zbin v3` MCTS nodes into ONE GPU batch."""
    flat_states = []
    post_indices: List[int] = []
    cand_list: List[np.ndarray] = []
    q_list: List[np.ndarray] = []
    pi_list: List[np.ndarray] = []
    se_list: List[np.ndarray] = []
    sd_list: List[np.ndarray] = []
    aux_list: List[np.ndarray] = []
    v_root_list: List[float] = []
    z_sym_list: List[float] = []
    z_post_list: List[np.ndarray] = []
    k_list: List[int] = []
    eco_list: List[int] = []

    for r in recs:
        k = int(r["k"])
        st_list = r["states"]
        pre_idx = len(flat_states)
        flat_states.extend(st_list)
        post_indices.extend(range(pre_idx + 1, pre_idx + 1 + k))
        cand_list.append(r["cand"])
        qv = r["q"]
        q_list.append(qv)
        pv = r.get("pi")
        if pv is not None and len(pv) == k and float(np.sum(pv)) > 0.5:
            pi_arr = np.asarray(pv, dtype=np.float32)
            pi_arr = np.clip(pi_arr, 0.0, 1.0)
            pi_arr = pi_arr / max(1e-9, float(pi_arr.sum()))
        else:
            ex = np.exp(np.clip((qv - float(np.max(qv))) / SOFTMAX_TAU, -20.0, 0.0))
            pi_arr = (ex / max(1e-9, float(ex.sum()))).astype(np.float32)
        pi_list.append(pi_arr)
        se_arr = r.get("se")
        sd_arr = r.get("sd")
        se_list.append(se_arr if se_arr is not None else np.zeros(k, dtype=np.float32))
        sd_list.append(sd_arr if sd_arr is not None else np.zeros(k, dtype=np.float32))
        aux_list.append(r["aux"])
        vr = float(r.get("v_root", float(np.dot(pi_arr, qv))))
        zs = float(r.get("z_sym", vr))
        v_root_list.append(vr)
        z_sym_list.append(zs)
        z_post_list.append(np.full((k,), zs, dtype=np.float32))
        k_list.append(k)
        eco_list.append(int(r["eco_id"]))

    B_st = len(flat_states)
    n_max = max(st[0] for st in flat_states)
    n_max = max(1, min(64, n_max))

    ent_np = np.zeros((B_st, n_max, F_ENT), dtype=np.float16)
    geom_np = np.zeros((B_st, n_max, 6), dtype=np.int8)
    los_np = np.zeros((B_st, n_max), dtype=np.uint64)
    glob_np = np.zeros((B_st, F_GLOBAL), dtype=np.float16)
    vm_np = np.zeros((B_st, n_max), dtype=np.float32)

    for bi, (ne, e_a, g_a, l_a, gl_a) in enumerate(flat_states):
        ni = min(ne, n_max)
        ef = min(F_ENT, int(e_a.shape[1]))
        ent_np[bi, :ni, :ef] = e_a[:ni, :ef]
        geom_np[bi, :ni] = g_a[:ni]
        los_np[bi, :ni] = l_a[:ni]
        glob_np[bi] = gl_a
        vm_np[bi, :ni] = 1.0

    ent_t = torch.from_numpy(ent_np).to(device, dtype=torch.float32, non_blocking=True)
    geom_t = torch.from_numpy(geom_np).to(device, non_blocking=True)
    los_i64 = torch.from_numpy(los_np.view(np.int64)).to(device, non_blocking=True)
    bit_idx = torch.arange(n_max, dtype=torch.int64, device=device).view(1, 1, n_max)
    los_bits = ((los_i64.unsqueeze(-1) >> bit_idx) & 1).to(torch.float32)
    vm_t = torch.from_numpy(vm_np).to(device, non_blocking=True)
    pair_t = reconstruct_pair_from_compact(geom_t, los_bits, vm_t)
    glob_t = torch.from_numpy(glob_np).to(device, dtype=torch.float32, non_blocking=True)

    B_nd = len(recs)
    K_max = max(k_list)
    q_pad = np.zeros((B_nd, K_max), dtype=np.float32)
    se_pad = np.zeros((B_nd, K_max), dtype=np.float32)
    sd_pad = np.zeros((B_nd, K_max), dtype=np.float32)
    pi_pad = np.zeros((B_nd, K_max), dtype=np.float32)
    k_mask = np.zeros((B_nd, K_max), dtype=np.bool_)
    cand_pad = np.zeros((B_nd, K_max, F_CAND), dtype=np.float16)
    pre_node_idx = np.zeros((B_nd,), dtype=np.int64)
    post_node_idx = np.zeros((B_nd, K_max), dtype=np.int64)
    post_eco_list: List[int] = []
    off = 0
    for ni_idx in range(B_nd):
        ki = k_list[ni_idx]
        pre_node_idx[ni_idx] = off
        post_node_idx[ni_idx, :ki] = np.arange(off + 1, off + 1 + ki, dtype=np.int64)
        post_node_idx[ni_idx, ki:] = off + 1
        off += 1 + ki
        q_pad[ni_idx, :ki] = q_list[ni_idx]
        se_pad[ni_idx, :ki] = np.nan_to_num(se_list[ni_idx][:ki], nan=0.0, posinf=50.0, neginf=0.0)
        sd_pad[ni_idx, :ki] = np.nan_to_num(sd_list[ni_idx][:ki], nan=0.0, posinf=150.0, neginf=0.0)
        pi_pad[ni_idx, :ki] = pi_list[ni_idx]
        cand_pad[ni_idx, :ki] = cand_list[ni_idx]
        k_mask[ni_idx, :ki] = True
        post_eco_list.extend([eco_list[ni_idx]] * ki)

    aux_flat = torch.from_numpy(np.concatenate(aux_list, axis=0)).to(device, dtype=torch.float32, non_blocking=True)
    q_flat = torch.from_numpy(np.concatenate(q_list, axis=0)).to(device, dtype=torch.float32, non_blocking=True)
    z_post_flat = torch.from_numpy(np.concatenate(z_post_list, axis=0)).to(device, dtype=torch.float32, non_blocking=True)

    return {
        "ent": ent_t,
        "pair": pair_t,
        "glob": glob_t,
        "pre_node_idx": torch.from_numpy(pre_node_idx).to(device, non_blocking=True),
        "post_node_idx": torch.from_numpy(post_node_idx).to(device, non_blocking=True),
        "post_idx": torch.tensor(post_indices, dtype=torch.int64, device=device),
        "cand_pad": torch.from_numpy(cand_pad).to(device, dtype=torch.float32, non_blocking=True),
        "aux_flat": aux_flat,
        "q_flat": q_flat,
        "z_post_flat": z_post_flat,
        "q_pad": torch.from_numpy(q_pad).to(device, non_blocking=True),
        "se_pad": torch.from_numpy(se_pad).to(device, non_blocking=True),
        "sd_pad": torch.from_numpy(sd_pad).to(device, non_blocking=True),
        "pi_pad": torch.from_numpy(pi_pad).to(device, non_blocking=True),
        "v_root": torch.tensor(v_root_list, dtype=torch.float32, device=device),
        "z_sym": torch.tensor(z_sym_list, dtype=torch.float32, device=device),
        "k_mask": torch.from_numpy(k_mask).to(device, non_blocking=True),
        "k_list": k_list,
        "eco": torch.tensor(eco_list, dtype=torch.int64, device=device),
        "post_eco": torch.tensor(post_eco_list, dtype=torch.int64, device=device),
        "val_pure_mask": torch.tensor(
            [1.0 if int(r.get("is_pure_val", 1)) != 0 else 0.0 for r in recs],
            dtype=torch.float32,
            device=device,
        ),
    }


def compute_afterstate_losses_gen82(
    model: HexAfterstateNetGen82,
    batch: Dict[str, torch.Tensor],
    use_bf16: bool = True,
    val_weight: float = 2.0,
    sym_mult: float = 1.25,
    z_blend: float = 0.50,
) -> Tuple[torch.Tensor, Dict[str, float]]:
    """Gen 82 Joint Loss (`Gen 82方案.md` Section Phase 1.3):
      1. `pi_mcts` KL Divergence Loss (4-ecosystem balanced).
      2. SNR-Filtered, Top-Rank/Arm-0 Focal Pairwise Ranking Loss (4-ecosystem balanced).
      3. 4-Ecosystem Balanced Huber Value Loss on `tanh((0.5 * V_root + 0.5 * Z_sym) / 175.0)`
         + tight 1B-vs-2B symmetric distillation (`1B-vs-2B MAE <= 0.005`).
    """
    with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=use_bf16):
        pre_n = batch["pre_node_idx"]
        post_n = batch["post_node_idx"]
        post_idx = batch["post_idx"]
        k_mask = batch["k_mask"]

        # 1B pass on all (pre + K post) states + exact 2B swapped pass on all pre states + strided post slice (~33% fewer FLOPs!)
        ent_c = batch["ent"].clamp(-3.0, 3.0)
        glob_c = batch["glob"].clamp(-3.0, 3.0)
        ent_clean = torch.cat([torch.zeros_like(ent_c[..., :1]), ent_c[..., 1:]], dim=-1)
        glob_clean = torch.cat([glob_c[..., :13], torch.zeros_like(glob_c[..., 13:14]), glob_c[..., 14:]], dim=-1)

        post_sub = post_idx[::3]
        swap_idx = torch.cat([pre_n, post_sub], dim=0)
        ent_s, pair_s, glob_s = swap_perspective_tensors(ent_clean[swap_idx], batch["pair"][swap_idx], glob_clean[swap_idx])

        B_main = ent_clean.size(0)
        h_cat = model._encode_clean_board(
            torch.cat([ent_clean, ent_s], dim=0),
            torch.cat([batch["pair"], pair_s], dim=0),
            torch.cat([glob_clean, glob_s], dim=0),
        )
        v_cat = model.val_head(h_cat).squeeze(-1)
        h_all = h_cat[:B_main]
        v_pos_raw = v_cat[:B_main]
        v_neg_sub = v_cat[B_main:]
        v_pos_sub = v_pos_raw[swap_idx]
        v_anti_sub = torch.tanh(0.5 * (v_pos_sub - v_neg_sub))
        n_pre = pre_n.size(0)
        v_anti_pre = v_anti_sub[:n_pre]
        v_anti_post_sub = v_anti_sub[n_pre:]

        v_1b_all = torch.tanh(v_pos_raw)
        aux_logits_all = model.aux_head(h_all)
        aux_prob_all = torch.sigmoid(aux_logits_all)

        logits_raw = model.score_candidates_set(
            h_all[pre_n].unsqueeze(1),
            h_all[post_n],
            batch["cand_pad"],
            v_1b_all[pre_n].unsqueeze(1),
            v_1b_all[post_n],
            aux_prob_all[post_n],
            k_mask,
        )

    logits_pad = logits_raw.float().masked_fill(~k_mask, -1e4)
    v_pre_2b_f = v_anti_pre.float()
    v_post_sub_2b_f = v_anti_post_sub.float()
    v_1b_f = v_1b_all.float()
    v_sym_pen = ((v_pos_sub.float() + v_neg_sub.float()) ** 2).mean()
    aux_logits_post = aux_logits_all[post_idx].float()
    aux_tgt = batch["aux_flat"].float().clamp(0.0, 1.0)
    q_flat = batch["q_flat"].float()
    z_post_flat = batch["z_post_flat"].float()
    q_pad = batch["q_pad"].float()
    se_pad = batch["se_pad"].float().clamp(min=0.0, max=60.0)
    eco_t = batch["eco"]
    post_eco_t = batch["post_eco"]

    q0 = q_pad[:, 0]
    q_masked_hi = torch.where(k_mask, q_pad, torch.full_like(q_pad, -1e9))
    q_masked_lo = torch.where(k_mask, q_pad, torch.full_like(q_pad, 1e9))
    q_spread = (q_masked_hi.max(dim=-1).values - q_masked_lo.min(dim=-1).values).clamp(min=0.0)
    is_contested = q0.abs() <= 185.0
    is_clutch = (~is_contested) & (q0.abs() <= 325.0) & (q_spread >= 8.0)
    is_blowout_swing = (~is_contested) & (~is_clutch) & (q_spread >= 14.0)
    tier_w = torch.where(is_contested, 1.0, torch.where(is_clutch, 0.75, torch.where(is_blowout_swing, 0.30, 0.0)))
    pre_round_norm = batch["glob"][pre_n, 0].float()
    round_w = torch.where(pre_round_norm <= EARLY_ROUND_GLOB_MAX, 1.35, 1.0)
    pol_w = round_w * tier_w

    # 1. Sharpened MCTS Search Visit Distribution `pi_mcts` KL Loss
    log_p = F.log_softmax(logits_pad, dim=-1)
    pi_tgt = batch["pi_pad"].float()
    kl_per_node = -(pi_tgt * log_p.clamp(min=-20.0)).sum(dim=-1)

    # 2. SNR-Filtered, Top-Rank/Arm-0 Focal Pairwise Loss (`K <= 24`)
    K_max = q_pad.size(1)
    dq = q_pad.unsqueeze(2) - q_pad.unsqueeze(1)
    dl = logits_pad.unsqueeze(2) - logits_pad.unsqueeze(1)
    se_i = se_pad.unsqueeze(2)
    se_j = se_pad.unsqueeze(1)
    idx_k = torch.arange(K_max, device=q_pad.device)
    is_i0 = (idx_k == 0).view(1, K_max, 1)
    is_j0 = (idx_k == 0).view(1, 1, K_max)
    se_pair = torch.where(
        is_i0,
        se_j,
        torch.where(is_j0, se_i, 0.5 * (se_i + se_j)),
    ).clamp(min=SE_FLOOR)
    z_snr = dq / se_pair

    best_k = q_masked_hi.argmax(dim=-1)
    is_i_best = idx_k.view(1, K_max, 1) == best_k.view(-1, 1, 1)
    is_j_best = idx_k.view(1, 1, K_max) == best_k.view(-1, 1, 1)
    q_no_best = q_masked_hi.masked_fill(idx_k.view(1, K_max) == best_k.view(-1, 1), -1e9)
    second_k = q_no_best.argmax(dim=-1)
    is_top2_pair = (is_i_best & (idx_k.view(1, 1, K_max) == second_k.view(-1, 1, 1))) | (
        is_j_best & (idx_k.view(1, K_max, 1) == second_k.view(-1, 1, 1))
    )
    focal_w = torch.where(is_top2_pair, 3.25, torch.where(is_i_best | is_j_best | is_i0 | is_j0, 2.35, 0.65))

    pol_active = is_contested | is_clutch | is_blowout_swing
    pair_valid = (
        k_mask.unsqueeze(2)
        & k_mask.unsqueeze(1)
        & (dq >= PAIR_MIN_DQ)
        & (z_snr >= PAIR_MIN_SNR_Z)
        & pol_active.view(-1, 1, 1)
    )
    node_scale = (q_spread / 2.5).clamp(min=8.0, max=24.0).view(-1, 1, 1)
    w_snr = torch.sigmoid((z_snr - 0.85) * 1.85)
    w_amp = torch.log1p((dq - 2.0).clamp(min=0.0) / node_scale)
    w_pair_all = pol_w.view(-1, 1, 1) * focal_w * w_snr * w_amp
    pair_loss_mat = F.softplus(0.65 - dl)

    # 3. 4-Ecosystem Balanced Huber Value Loss with Unbiased MCTS Expectation + Staged `z_blend` Annealing!
    #    Blends in `tanh` output space (`(1-zb)*tanh(V_unbiased/175) + zb*tanh(Z_sym/175)`) to eliminate
    #    single-rollout Jensen compression bias while preserving long-horizon terminal grounding!
    zb = float(z_blend)
    v_root_t = batch["v_root"].float()
    z_sym_t = batch["z_sym"].float()
    q_ex = torch.softmax(torch.where(k_mask, q_pad / SOFTMAX_TAU, torch.full_like(q_pad, -1e4)), dim=-1)
    q_soft = (q_ex * q_pad).sum(dim=-1)
    v_mcts_unbiased = 0.50 * q0 + 0.35 * q_soft + 0.15 * v_root_t
    v_tgt_pre = (1.0 - zb) * torch.tanh(v_mcts_unbiased / VALUE_SCALE) + zb * torch.tanh(z_sym_t / VALUE_SCALE)
    v_tgt_post = (1.0 - 0.35 * zb) * torch.tanh(q_flat / VALUE_SCALE) + (0.35 * zb) * torch.tanh(z_post_flat / VALUE_SCALE)

    v_pm = batch.get("val_pure_mask")
    has_partial_pm = v_pm is not None and float(v_pm.sum().item()) > 0.5 and float(v_pm.min().item()) < 0.5
    pm_pre = v_pm.float() if has_partial_pm else torch.ones_like(v_tgt_pre)
    pm_post = pm_pre.unsqueeze(1).expand_as(k_mask)[k_mask] if has_partial_pm else torch.ones_like(v_tgt_post)

    huber_2b_pre = F.smooth_l1_loss(v_pre_2b_f, v_tgt_pre, beta=0.08, reduction="none")
    huber_2b_post_sub = F.smooth_l1_loss(v_post_sub_2b_f, v_tgt_post[::3], beta=0.08, reduction="none")
    huber_1b_pre = F.smooth_l1_loss(v_1b_f[pre_n], v_tgt_pre, beta=0.08, reduction="none")
    huber_1b_post = F.smooth_l1_loss(v_1b_f[post_idx], v_tgt_post, beta=0.08, reduction="none")
    pm_post_sub = pm_post[::3]
    post_eco_sub = post_eco_t[::3]

    kl_eco_losses = []
    kl_eco_weights = []
    pr_eco_losses = []
    pr_eco_weights = []
    val2b_eco_losses = []
    val1b_eco_losses = []
    val_eco_weights = []

    for eid in (0, 1, 2, 3):
        em = eco_t == eid
        if not em.any():
            continue
        pw_e = pol_w * em.float()
        pw_sum = pw_e.sum()
        if float(pw_sum.item()) > 0.5:
            n_act_e = int((pw_e > 0.0).sum().item())
            kl_eco_losses.append((kl_per_node * pw_e).sum() / pw_sum.clamp(min=1e-6))
            kl_eco_weights.append(min(1.0, n_act_e / 4.0))
        pv_e = pair_valid & em.view(-1, 1, 1)
        if pv_e.any():
            wp_e = w_pair_all[pv_e]
            wp_sum = wp_e.sum()
            if float(wp_sum.item()) > 1e-4:
                n_nd_e = int(pv_e.any(dim=(1, 2)).sum().item())
                pr_eco_losses.append((wp_e * pair_loss_mat[pv_e]).sum() / wp_sum.clamp(min=1e-6))
                pr_eco_weights.append(min(1.0, n_nd_e / 4.0))

        vm_pre_e = pm_pre * em.float()
        vm_post_e = pm_post * (post_eco_t == eid).float()
        vm_post_sub_e = pm_post_sub * (post_eco_sub == eid).float()
        if float(vm_pre_e.sum().item()) > 0.5:
            n_ve = int((vm_pre_e > 0.0).sum().item())
            l2_pre_e = (huber_2b_pre * vm_pre_e).sum() / vm_pre_e.sum().clamp(min=1.0)
            l1_pre_e = (huber_1b_pre * vm_pre_e).sum() / vm_pre_e.sum().clamp(min=1.0)
            l2_post_e = (
                (huber_2b_post_sub * vm_post_sub_e).sum() / vm_post_sub_e.sum().clamp(min=1.0)
                if float(vm_post_sub_e.sum().item()) > 0.5
                else l2_pre_e
            )
            l1_post_e = (
                (huber_1b_post * vm_post_e).sum() / vm_post_e.sum().clamp(min=1.0)
                if float(vm_post_e.sum().item()) > 0.5
                else l1_pre_e
            )
            val2b_eco_losses.append(0.75 * l2_pre_e + 0.25 * l2_post_e)
            val1b_eco_losses.append(0.75 * l1_pre_e + 0.25 * l1_post_e)
            val_eco_weights.append(min(1.0, n_ve / 4.0))

    loss_kl = (
        sum(w * l for w, l in zip(kl_eco_weights, kl_eco_losses)) / max(1e-6, sum(kl_eco_weights))
        if kl_eco_losses
        else logits_raw.sum() * 0.0
    )
    loss_pair = (
        sum(w * l for w, l in zip(pr_eco_weights, pr_eco_losses)) / max(1e-6, sum(pr_eco_weights))
        if pr_eco_losses
        else logits_raw.sum() * 0.0
    )
    if val2b_eco_losses:
        vw_tot = max(1e-6, sum(val_eco_weights))
        loss_val_2b = sum(w * l for w, l in zip(val_eco_weights, val2b_eco_losses)) / vw_tot
        loss_val_1b = sum(w * l for w, l in zip(val_eco_weights, val1b_eco_losses)) / vw_tot
    else:
        loss_val_2b = huber_2b_pre.mean()
        loss_val_1b = huber_1b_pre.mean()

    v_sub_2b_all = torch.cat([v_pre_2b_f, v_post_sub_2b_f], dim=0)
    loss_1b2b = F.smooth_l1_loss(v_1b_f[swap_idx], v_sub_2b_all.detach(), beta=0.03)
    loss_val = loss_val_2b + 0.90 * loss_val_1b + (0.95 * float(sym_mult)) * loss_1b2b + (0.55 * float(sym_mult)) * v_sym_pen

    # 4. Auxiliary Next-Round Casualty & Morale-Collapse Risk BCE
    loss_aux = F.binary_cross_entropy_with_logits(aux_logits_post, aux_tgt)

    loss_tot = 1.00 * loss_kl + 2.30 * loss_pair + float(val_weight) * loss_val + 0.25 * loss_aux
    metrics = {
        "tot": float(loss_tot.item()),
        "kl": float(loss_kl.item()),
        "pair": float(loss_pair.item()),
        "val": float(loss_val.item()),
        "sym": float(v_sym_pen.item()),
        "aux": float(loss_aux.item()),
    }
    return loss_tot, metrics


@torch.inference_mode()
def evaluate_afterstate_records_v3(
    model: HexAfterstateNetGen82,
    recs: List[Dict[str, object]],
    device: torch.device,
    microbatch: int = 48,
) -> Dict[str, float]:
    model.eval()
    pair10_ok = 0.0
    pair10_tot = 0.0
    pair10_con_ok = 0.0
    pair10_con_tot = 0.0
    pair20_ok = 0.0
    pair20_tot = 0.0
    pair_snr_ok = 0.0
    pair_snr_tot = 0.0
    pair_top_ok = 0.0
    pair_top_tot = 0.0
    top1_gain = 0.0
    oracle_gain = 0.0
    val_mae_2b = 0.0
    val_mae_1b = 0.0
    val_mae_zblend = 0.0
    mae_1b_vs_2b = 0.0
    val_n = 0
    aux_bce_sum = 0.0
    aux_n = 0
    eco_p10_ok = [0.0, 0.0, 0.0, 0.0]
    eco_p10_tot = [0.0, 0.0, 0.0, 0.0]

    for i in range(0, len(recs), microbatch):
        sub = recs[i : i + microbatch]
        batch = collate_afterstate_microbatch_v3(sub, device)
        with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
            h_all, v_all, v_pos_raw, _, aux_prob_all, aux_logits_all = model.forward_board_train(
                batch["ent"], batch["pair"], batch["glob"]
            )
            v_1b_all = torch.tanh(v_pos_raw)
            pre_n = batch["pre_node_idx"]
            post_n = batch["post_node_idx"]
            logits_pad = model.score_candidates_set(
                h_all[pre_n].unsqueeze(1),
                h_all[post_n],
                batch["cand_pad"],
                v_1b_all[pre_n].unsqueeze(1),
                v_1b_all[post_n],
                aux_prob_all[post_n],
                batch["k_mask"],
            )
        logits_np = logits_pad.float().cpu().numpy()
        v_pre_2b = v_all[pre_n].float().cpu().numpy()
        v_pre_1b = v_1b_all[pre_n].float().cpu().numpy()
        aux_bce_sum += float(
            F.binary_cross_entropy_with_logits(
                aux_logits_all[batch["post_idx"]].float(), batch["aux_flat"].float().clamp(0.0, 1.0), reduction="sum"
            ).item()
        )
        aux_n += int(batch["aux_flat"].numel())

        for bi, r in enumerate(sub):
            k = int(r["k"])
            eco = int(r["eco_id"])
            sc = logits_np[bi, :k]
            qs = r["q"]
            ex_q = np.exp(np.clip((qs - float(np.max(qs))) / SOFTMAX_TAU, -20.0, 0.0))
            pi_q = ex_q / max(1e-9, float(ex_q.sum()))
            v_root_true = 0.5 * float(qs[0]) + 0.5 * float(np.dot(pi_q, qs))
            vt = math.tanh(v_root_true / VALUE_SCALE)
            zs = float(r.get("z_sym", v_root_true))
            vt_zb = math.tanh((0.5 * float(r.get("v_root", v_root_true)) + 0.5 * zs) / VALUE_SCALE)
            val_mae_2b += abs(float(v_pre_2b[bi]) - vt)
            val_mae_1b += abs(float(v_pre_1b[bi]) - vt)
            val_mae_zblend += abs(float(v_pre_2b[bi]) - vt_zb)
            mae_1b_vs_2b += abs(float(v_pre_1b[bi]) - float(v_pre_2b[bi]))
            val_n += 1
            best_m = int(np.argmax(sc))
            best_o = int(np.argmax(qs))
            top1_gain += float(qs[best_m] - qs[0])
            oracle_gain += float(qs[best_o] - qs[0])
            is_con = abs(float(qs[0])) <= CONTESTED_Q_MAX
            ses = r.get("se")
            for a in range(k):
                for b_i in range(k):
                    dq = float(qs[a] - qs[b_i])
                    if dq >= 10.0:
                        pair10_tot += 1.0
                        ok = 1.0 if sc[a] > sc[b_i] else (0.5 if sc[a] == sc[b_i] else 0.0)
                        pair10_ok += ok
                        if ses is not None and len(ses) == k:
                            se_ab = float(ses[b_i]) if a == 0 else (float(ses[a]) if b_i == 0 else 0.5 * float(ses[a] + ses[b_i]))
                            if dq / max(4.0, se_ab) >= 1.5:
                                pair_snr_tot += 1.0
                                pair_snr_ok += ok
                        if a == best_o or b_i == best_o or a == 0 or b_i == 0:
                            pair_top_tot += 1.0
                            pair_top_ok += ok
                        if is_con:
                            pair10_con_tot += 1.0
                            pair10_con_ok += ok
                        if 0 <= eco < 4:
                            eco_p10_tot[eco] += 1.0
                            eco_p10_ok[eco] += ok
                    if dq >= 20.0:
                        pair20_tot += 1.0
                        pair20_ok += 1.0 if sc[a] > sc[b_i] else (0.5 if sc[a] == sc[b_i] else 0.0)

    n_nd = max(1, len(recs))
    return {
        "n_nodes": len(recs),
        "pair_auc_10": 100.0 * pair10_ok / max(1.0, pair10_tot),
        "pair_auc_10_contested": 100.0 * pair10_con_ok / max(1.0, pair10_con_tot),
        "pair_auc_10_focal": 100.0 * pair_top_ok / max(1.0, pair_top_tot),
        "pair_auc_snr": 100.0 * pair_snr_ok / max(1.0, pair_snr_tot),
        "pair_auc_20": 100.0 * pair20_ok / max(1.0, pair20_tot),
        "pale_auc_10": 100.0 * eco_p10_ok[0] / max(1.0, eco_p10_tot[0]),
        "liv_auc_10": 100.0 * eco_p10_ok[1] / max(1.0, eco_p10_tot[1]),
        "beast_auc_10": 100.0 * eco_p10_ok[2] / max(1.0, eco_p10_tot[2]),
        "mirror_auc_10": 100.0 * eco_p10_ok[3] / max(1.0, eco_p10_tot[3]),
        "top1_gain": top1_gain / n_nd,
        "oracle_gain": oracle_gain / n_nd,
        "val_mae": val_mae_2b / max(1, val_n),
        "val_mae_1b": val_mae_1b / max(1, val_n),
        "val_mae_zblend": val_mae_zblend / max(1, val_n),
        "mae_1b_vs_2b": mae_1b_vs_2b / max(1, val_n),
        "aux_bce": aux_bce_sum / max(1, aux_n),
    }


def _shard_prefetch_worker(shard_paths: List[pathlib.Path], out_q: queue.Queue, stop_ev: threading.Event):
    def _load_one(sp: pathlib.Path):
        raw = zlib.decompress(sp.read_bytes())
        return sp.name, unpack_afterstate_binary(raw)

    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
        futs = []
        idx = 0
        while idx < len(shard_paths) or futs:
            if stop_ev.is_set():
                break
            while idx < len(shard_paths) and len(futs) < 3:
                futs.append(ex.submit(_load_one, shard_paths[idx]))
                idx += 1
            if futs:
                out_q.put(futs.pop(0).result())
    out_q.put(None)


def train_and_export(args, shard_paths: List[pathlib.Path], val32_path: pathlib.Path, val64_path: pathlib.Path):
    # Release any ORT/TRT GPU session from sampling before PyTorch allocates VRAM (single GPU owner!)
    gc.collect()
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"[Train Gen82] Device={device} ({torch.cuda.get_device_name(0) if device.type=='cuda' else 'CPU'})", flush=True)

    val_recs = unpack_afterstate_binary(zlib.decompress(val32_path.read_bytes()))
    val64_recs = unpack_afterstate_binary(zlib.decompress(val64_path.read_bytes()))
    print(
        f"[Val] Unbiased CRN32_G82 34R: {len(val_recs):,} nodes ({_summarize_shard_recs(val_recs)})\n"
        f"      Unbiased CRN64_G82 34R: {len(val64_recs):,} nodes ({_summarize_shard_recs(val64_recs)})",
        flush=True,
    )

    cfg = {
        "d_model": 320,
        "n_heads": 8,
        "n_layers": 6,
        "d_ff": 1280,
        "head_hidden": 256,
        "f_ent": F_ENT,
        "f_cand": F_CAND,
        "f_global": F_GLOBAL,
        "shared_pair_bias": True,
    }
    model = build_gen82_afterstate_9m(
        dropout=args.dropout,
        f_ent=F_ENT,
        shared_pair_bias=True,
    ).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    print(
        f"[Model Gen82] HexAfterstateNetGen82 ({cfg['d_model']}d/{cfg['n_heads']}H/{cfg['n_layers']}L/{cfg['d_ff']}ff/f_ent={F_ENT}) "
        f"params={n_params:,} ({n_params/1e6:.2f}M)",
        flush=True,
    )

    if args.resume_ckpt and pathlib.Path(args.resume_ckpt).exists():
        rck = torch.load(args.resume_ckpt, map_location=device, weights_only=False)
        model.load_state_dict(rck["state_dict"])
        print(f"[WarmStart] Loaded {args.resume_ckpt}", flush=True)

    s0_n = len(unpack_afterstate_binary(zlib.decompress(shard_paths[0].read_bytes())))
    steps_per_epoch = max(1, (len(shard_paths) * s0_n) // (args.microbatch * args.grad_accum))
    total_steps = max(100, steps_per_epoch * args.epochs)
    warmup_steps = max(30, int(0.06 * total_steps))
    print(
        f"[Schedule] shards={len(shard_paths)} est_nodes/shard={s0_n:,} est_total={len(shard_paths)*s0_n:,} "
        f"steps/ep~={steps_per_epoch} total_steps~={total_steps} val_w={args.val_weight:.2f} z_blend={args.z_blend:.2f}",
        flush=True,
    )

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=2e-2, betas=(0.9, 0.98))

    def lr_lambda(step: int) -> float:
        if step < warmup_steps:
            return float(step + 1) / float(warmup_steps)
        prog = min(1.0, float(step - warmup_steps) / float(max(1, total_steps - warmup_steps)))
        return 0.04 + 0.96 * 0.5 * (1.0 + math.cos(math.pi * prog))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_lambda)
    ckpt_out = pathlib.Path(args.out_ckpt)
    onnx_out = pathlib.Path(args.out_onnx)
    head_out = pathlib.Path(args.out_head)
    best_score = -1e9
    rng = np.random.default_rng(82001)
    t_train0 = time.perf_counter()

    for ep in range(1, args.epochs + 1):
        model.train()
        order = list(shard_paths)
        rng.shuffle(order)

        # Staged terminal `Z_sym` annealing (`Gen 82方案.md` line 66): anchor long-horizon direction early,
        # then anneal to 0.0 so final epochs converge to zero-noise unbiased MCTS/CRN calibration!
        if args.epochs <= 2:
            ep_zb = 0.0
        elif ep <= 2:
            ep_zb = min(float(args.z_blend), 0.15)
        elif ep <= max(3, args.epochs // 2):
            ep_zb = min(float(args.z_blend), 0.05)
        else:
            ep_zb = 0.0

        pq: queue.Queue = queue.Queue(maxsize=2)
        stop_ev = threading.Event()
        th = threading.Thread(target=_shard_prefetch_worker, args=(order, pq, stop_ev), daemon=True)
        th.start()

        ep_t0 = time.perf_counter()
        ep_nodes = 0
        ep_states = 0
        loss_acc = {"tot": 0.0, "kl": 0.0, "pair": 0.0, "val": 0.0, "sym": 0.0, "aux": 0.0}
        loss_cnt = 0
        opt.zero_grad(set_to_none=True)
        accum_i = 0
        peak_vram_gb = 0.0

        while True:
            item = pq.get()
            if item is None:
                break
            _sname, recs = item
            perm = rng.permutation(len(recs))
            for start in range(0, len(recs), args.microbatch):
                idxs = perm[start : start + args.microbatch]
                if len(idxs) < 8:
                    continue
                sub = [recs[int(j)] for j in idxs]
                tot_st = sum(1 + int(r["k"]) for r in sub)
                n_splits = max(1, (tot_st + 447) // 448)
                if n_splits > 1:
                    step_sz = max(1, (len(sub) + n_splits - 1) // n_splits)
                    chunks = [sub[ci : ci + step_sz] for ci in range(0, len(sub), step_sz)]
                else:
                    chunks = [sub]
                n_sub = max(1, len(sub))
                for ch in chunks:
                    if not ch:
                        continue
                    batch = collate_afterstate_microbatch_v3(ch, device)
                    loss, m = compute_afterstate_losses_gen82(
                        model,
                        batch,
                        use_bf16=(device.type == "cuda"),
                        val_weight=args.val_weight,
                        z_blend=ep_zb,
                    )
                    (loss * (float(len(ch)) / float(n_sub * args.grad_accum))).backward()
                    ep_nodes += len(ch)
                    ep_states += int(batch["ent"].size(0))
                    for mk in loss_acc:
                        loss_acc[mk] += m[mk]
                    loss_cnt += 1
                accum_i += 1
                if accum_i >= args.grad_accum:
                    torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                    opt.step()
                    sched.step()
                    opt.zero_grad(set_to_none=True)
                    accum_i = 0
            if device.type == "cuda":
                peak_vram_gb = max(peak_vram_gb, torch.cuda.max_memory_allocated() / 1e9)
            del recs
            gc.collect()

        if accum_i > 0:
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            sched.step()
            opt.zero_grad(set_to_none=True)

        th.join(timeout=5.0)
        val_m = evaluate_afterstate_records_v3(model, val_recs, device, microbatch=48)
        val64_m = evaluate_afterstate_records_v3(model, val64_recs, device, microbatch=48)
        ep_dt = time.perf_counter() - ep_t0
        cur_lr = opt.param_groups[0]["lr"]
        print(
            f"[Ep {ep:02d}/{args.epochs:02d} {ep_dt:5.1f}s zb={ep_zb:.2f} | nd={ep_nodes:,} st={ep_states:,} VRAM={peak_vram_gb:.2f}GB lr={cur_lr:.2e}] "
            f"L={loss_acc['tot']/max(1,loss_cnt):.3f}(kl={loss_acc['kl']/max(1,loss_cnt):.3f} pr={loss_acc['pair']/max(1,loss_cnt):.3f} "
            f"v={loss_acc['val']/max(1,loss_cnt):.3f} sym={loss_acc['sym']/max(1,loss_cnt):.4f}) | "
            f"CRN64={val64_m['pair_auc_10']:.2f}%(snr={val64_m['pair_auc_snr']:.2f}% con={val64_m['pair_auc_10_contested']:.2f}% foc={val64_m['pair_auc_10_focal']:.2f}% "
            f"P={val64_m['pale_auc_10']:.1f}% L={val64_m['liv_auc_10']:.1f}% B={val64_m['beast_auc_10']:.1f}% M={val64_m['mirror_auc_10']:.1f}%) "
            f"Top1={val64_m['top1_gain']:+.2f}/{val64_m['oracle_gain']:+.2f} "
            f"ValMAE={val64_m['val_mae']:.4f}(zb={val64_m['val_mae_zblend']:.4f}) 1B2B={val64_m['mae_1b_vs_2b']:.4f}",
            flush=True,
        )

        v64_auc = 0.55 * val64_m["pair_auc_10"] + 0.45 * val64_m["pair_auc_10_contested"]
        v64_eco_min = min(
            val64_m["pale_auc_10"], val64_m["liv_auc_10"], val64_m["beast_auc_10"], val64_m["mirror_auc_10"]
        )
        sel_score = (
            0.20 * val_m["pair_auc_10"]
            + 0.60 * v64_auc
            + 0.20 * v64_eco_min
            - 45.0 * val64_m["val_mae"]
            - 60.0 * max(0.0, val64_m["mae_1b_vs_2b"] - 0.006)
        )
        if sel_score > best_score:
            best_score = sel_score
            torch.save(
                {
                    "version": 7,
                    "gen": 82,
                    "arch": "HexAfterstateNetGen82",
                    "value_scale": VALUE_SCALE,
                    "softmax_tau": SOFTMAX_TAU,
                    "pair_min_dq": PAIR_MIN_DQ,
                    "pair_min_snr_z": PAIR_MIN_SNR_Z,
                    "cfg": cfg,
                    "state_dict": {k: v.detach().cpu() for k, v in model.state_dict().items()},
                    "val_metrics": val_m,
                    "val64_metrics": val64_m,
                    "epoch": ep,
                    "n_params": n_params,
                },
                ckpt_out,
            )
            print(
                f"  -> Saved NEW BEST Gen82 ({ckpt_out.name}: CRN64={val64_m['pair_auc_10']:.2f}%, "
                f"ValMAE={val64_m['val_mae']:.4f}, 1B2B={val64_m['mae_1b_vs_2b']:.4f})",
                flush=True,
            )

    # Optional short frozen-backbone 1B value distillation pass if `1B-vs-2B MAE > 0.0055`!
    ckpt = torch.load(ckpt_out, map_location=device, weights_only=False)
    model.load_state_dict(ckpt["state_dict"])
    if float(ckpt["val64_metrics"]["mae_1b_vs_2b"]) > 0.0055:
        print("[1B-Distill] Running 1-epoch frozen-backbone val_head 1B symmetry refinement...", flush=True)
        for name, p in model.named_parameters():
            p.requires_grad = name.startswith("val_head.")
        opt_vh = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad], lr=1.5e-4, weight_decay=1e-3)
        model.eval()
        for sp in shard_paths[:16]:
            recs_d = unpack_afterstate_binary(zlib.decompress(sp.read_bytes()))
            for st_i in range(0, len(recs_d), 64):
                sub_d = recs_d[st_i : st_i + 64]
                if len(sub_d) < 8:
                    continue
                b_d = collate_afterstate_microbatch_v3(sub_d, device)
                _, v_anti_d, v_pos_d, v_neg_d, _, _ = model.forward_board_train(b_d["ent"], b_d["pair"], b_d["glob"])
                v_1b_d = torch.tanh(v_pos_d.float())
                pre_d = b_d["pre_node_idx"]
                qp_d = b_d["q_pad"].float()
                km_d = b_d["k_mask"]
                qex_d = torch.softmax(torch.where(km_d, qp_d / SOFTMAX_TAU, torch.full_like(qp_d, -1e4)), dim=-1)
                vt_d = torch.tanh((0.50 * qp_d[:, 0] + 0.35 * (qex_d * qp_d).sum(dim=-1) + 0.15 * b_d["v_root"].float()) / VALUE_SCALE)
                l_vh = (
                    2.5 * F.smooth_l1_loss(v_1b_d, v_anti_d.float().detach(), beta=0.02)
                    + 1.0 * F.smooth_l1_loss(v_anti_d.float()[pre_d], vt_d, beta=0.08)
                    + 0.8 * ((v_pos_d.float() + v_neg_d.float()) ** 2).mean()
                )
                opt_vh.zero_grad(set_to_none=True)
                l_vh.backward()
                opt_vh.step()
            del recs_d
        for p in model.parameters():
            p.requires_grad = True
        val_m2 = evaluate_afterstate_records_v3(model, val_recs, device, microbatch=48)
        val64_m2 = evaluate_afterstate_records_v3(model, val64_recs, device, microbatch=48)
        ckpt["state_dict"] = {k: v.detach().cpu() for k, v in model.state_dict().items()}
        ckpt["val_metrics"] = val_m2
        ckpt["val64_metrics"] = val64_m2
        torch.save(ckpt, ckpt_out)
        print(
            f"  -> After 1B-Distill: CRN64={val64_m2['pair_auc_10']:.2f}%, ValMAE={val64_m2['val_mae']:.4f}, 1B2B={val64_m2['mae_1b_vs_2b']:.4f}",
            flush=True,
        )

    model.eval()
    b_chk = collate_afterstate_microbatch_v3(val64_recs[:16], device)
    es, ps, gs = swap_perspective_tensors(b_chk["ent"], b_chk["pair"], b_chk["glob"])
    with torch.inference_mode():
        _, vp, _ = model.forward_board(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        _, vn, _ = model.forward_board(es, ps, gs)
        anti_err = float((vp + vn).abs().max().item())

    # Clear stale TRT engine cache for this ONNX stem so updated weights always rebuild cleanly!
    trt_cache = onnx_out.parent / ".trt_cache"
    if trt_cache.exists():
        for cf in trt_cache.glob(f"*{onnx_out.stem}*"):
            try:
                cf.unlink()
            except Exception:
                pass

    export_afterstate_gen79_to_onnx(model, onnx_out, head_out)
    bm64 = ckpt["val64_metrics"]
    print(
        f"\n=== GEN 82 TRAINING & EXPORT COMPLETE ({(time.perf_counter()-t_train0)/60.0:.1f} min) ===\n"
        f"Params={n_params:,} ({n_params/1e6:.2f}M)\n"
        f"Unbiased CRN64_G82 34R: PairAUC(>=10)={bm64['pair_auc_10']:.2f}% (Contested={bm64['pair_auc_10_contested']:.2f}%, "
        f"Focal={bm64['pair_auc_10_focal']:.2f}%) | Pale={bm64['pale_auc_10']:.2f}% Liv={bm64['liv_auc_10']:.2f}% "
        f"Beast={bm64['beast_auc_10']:.2f}% Mir={bm64['mirror_auc_10']:.2f}%\n"
        f"ValMAE={bm64['val_mae']:.4f} (ValMAE_1B={bm64['val_mae_1b']:.4f}, ZBlendMAE={bm64['val_mae_zblend']:.4f}) | "
        f"1B-vs-2B MAE={bm64['mae_1b_vs_2b']:.4f}\n"
        f"Exact PyTorch Antisym |V++V-|={anti_err:.2e}\n"
        f"Exported: {ckpt_out.name} | {onnx_out.name} | {head_out.name}",
        flush=True,
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--shard-dir", type=str, default=str(DEFAULT_SHARD_DIR))
    ap.add_argument("--val-dir", type=str, default="")
    ap.add_argument("--n-shards", type=int, default=50)
    ap.add_argument("--seed-base", type=int, default=8210001)
    ap.add_argument("--procgen-per-shard", type=int, default=576)
    ap.add_argument("--val-procgen", type=int, default=260)
    ap.add_argument("--nodes-per-battle", type=int, default=8)
    ap.add_argument("--mcts-sims", type=int, default=28)
    ap.add_argument("--leaf-horizon", type=int, default=6)
    ap.add_argument("--n-screen", type=int, default=6)
    ap.add_argument("--n-refine", type=int, default=14)
    ap.add_argument("--n-tight", type=int, default=42)
    ap.add_argument("--v6r-blend", type=float, default=0.50)
    ap.add_argument("--dagger-prob", type=float, default=0.30)
    ap.add_argument("--hard-delta", type=float, default=8.0)
    ap.add_argument("--quiet-keep", type=float, default=0.14)
    ap.add_argument("--teacher-onnx", type=str, default=str(DATA_DIR / "gen81_afterstate_4m.onnx"))
    ap.add_argument("--teacher-head", type=str, default=str(DATA_DIR / "gen81_afterstate_head.bin"))
    ap.add_argument("--telemetry-json", type=str, default=str(DATA_DIR / "live_telemetry_clean.json"))
    ap.add_argument("--val-weight", type=float, default=2.0)
    ap.add_argument("--z-blend", type=float, default=0.50)
    ap.add_argument("--epochs", type=int, default=10)
    ap.add_argument("--microbatch", type=int, default=64)
    ap.add_argument("--grad-accum", type=int, default=3)
    ap.add_argument("--lr", type=float, default=5.0e-4)
    ap.add_argument("--dropout", type=float, default=0.08)
    ap.add_argument("--replay-dir", type=str, default="", help="Optional EI-1 replay shard dir for EI-2 warm-start")
    ap.add_argument("--replay-shards", type=int, default=0, help="Number of replay shards to mix into training")
    ap.add_argument("--regen", action="store_true")
    ap.add_argument("--regen-val", action="store_true")
    ap.add_argument("--gen-only", action="store_true")
    ap.add_argument("--train-only", action="store_true")
    ap.add_argument("--resume-ckpt", type=str, default="")
    ap.add_argument("--out-ckpt", type=str, default=str(DATA_DIR / "gen82_ei1_9m.pt"))
    ap.add_argument("--out-onnx", type=str, default=str(DATA_DIR / "gen82_ei1_9m.onnx"))
    ap.add_argument("--out-head", type=str, default=str(DATA_DIR / "gen82_ei1_head.bin"))
    args = ap.parse_args()

    if args.gen_only == args.train_only:
        raise SystemExit("ERROR: Specify exactly one of --gen-only or --train-only (ORT/TRT and PyTorch CUDA must run in separate processes).")

    if args.train_only:
        sdir = pathlib.Path(args.shard_dir)
        vdir = pathlib.Path(args.val_dir) if args.val_dir else sdir
        shard_paths = sorted(sdir.glob("shard_*.zbin"))[: args.n_shards]
        if args.replay_dir and args.replay_shards > 0:
            rdir = pathlib.Path(args.replay_dir)
            r_paths = sorted(rdir.glob("shard_*.zbin"))[: args.replay_shards]
            shard_paths = shard_paths + r_paths
            print(f"[Replay] Mixed {len(r_paths)} replay shards from {rdir} -> total {len(shard_paths)} shards", flush=True)
        val32_path = vdir / "val_crn32_g82.zbin"
        val64_path = vdir / "val_crn64_g82.zbin"
        assert len(shard_paths) >= 1, f"No shards found in {sdir}"
        assert val32_path.exists() and val64_path.exists(), f"Missing val sets in {vdir}"
        train_and_export(args, shard_paths, val32_path, val64_path)
        return

    generate_shards(args)


if __name__ == "__main__":
    main()
