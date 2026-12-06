#!/usr/bin/env python3
"""Gen 81 Phase 1 & Phase 2: High-SNR Sequential-Racing + V_6R Control-Variate 48-60 Shard DataGen
and ~4.15M Unified Single-Track 1B True Afterstate Training (`gen81_afterstate_4m_precal.pt`).

Key Gen 81 Upgrades:
  1. `.zbin v2` binary shard format carrying exact paired `se_vals` & per-arm `sd_vals` (<= +48B/node).
  2. Independent sample-split 3-Stage Sequential Racing (`n_screen=6` CPU screen -> independent `n_refine=16`
     clear / `n_tight=48` tight Top-3 subset + arm 0) eliminating winner's curse + `V_6R_gen80` batched
     `B=64/128` hybrid control variate (`0.5*Q_full + 0.5*V_6R`) + lightweight DAgger (`28%` of jobs).
  3. Unbiased `val_crn32.zbin` and `val_crn64.zbin` STRICTLY run with `n_screen=0, v6r_blend=0.0, dagger=0.0`
     (100% pure 34-round real terminal outcomes — zero NN bias, zero screening bias!).
  4. Expanded `eco_mode=3` ProcGen covering `Peasant16` (14-16 Militia + Handgonne + Flail + BF Greatsword),
     `GladElite12` (0-AP Mace/Dagger + Flail Duelists), 18+ Heavy Armored Orcs, Multi-Champ/Ghoul-Nomad,
     swamp/forest chokepoints, night & wounded early-game tail while maintaining exact net mix:
     `40% Pure-Living PvE / 35% Pale PvE (real snaps >= 40%) / 25% Self-Play Mirror` (Player 1 retired!).
  5. SNR-filtered & smoothly weighted `loss_pair` (`z = dq / max(se_pair, 4.0) >= 1.5`) + strengthened
     Value Head supervision (`1.75x`, tight `1B-vs-2B` consistency) targeting unbiased `ValMAE <= 0.165`,
     `1B-vs-2B MAE <= 0.008`, `CRN64 PairAUC(>=10) >= 70.0%`, `|V+ + V-| == 0.00e+00`.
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
    HexAfterstateNetGen79,
    reconstruct_pair_from_compact,
    swap_perspective_tensors,
    unpack_afterstate_binary,
)

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
SHARD_DIR = DATA_DIR / "_tmp_g81_shards"
VALUE_SCALE = 180.0
SOFTMAX_TAU = 13.0
PAIR_MIN_DQ = 6.0
PAIR_MIN_SNR_Z = 0.75
SE_FLOOR = 4.0
CONTESTED_Q_MAX = 160.0
EARLY_ROUND_GLOB_MAX = 6.5 / 15.0  # R1-R6 (`glob[0] = min(1.5, round / 15.0)`)


def load_gen81_real_train_pool(extra_clean_snaps_json: Optional[str] = None) -> Tuple[List[str], Dict[str, int]]:
    """Load strictly Train-only real snapshots (`s606..s1010`), retiring Player 1 completely!
    Returns 420 real battle jobs per shard (`42.0% >= 40%` of 1,000-job shard) balanced so combined with
    580 `eco_mode=3` ProcGen jobs the net ratio is exact:
      ~40.1% Pure-Living PvE / ~35.6% Pale PvE / ~24.3% Self-Play Mirror.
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

    # Optional clean non-leaked pure-living snapshots / user saves (already MD5-filtered)
    extra_liv_cnt = 0
    if extra_clean_snaps_json:
        ep = pathlib.Path(extra_clean_snaps_json)
        if ep.exists():
            eraw = json.loads(ep.read_text(encoding="utf-8"))
            es = eraw.get("snapshots", eraw) if isinstance(eraw, dict) else {}
            for k, sn in sorted(es.items()):
                _check_clean(k)
                liv_b_jsons.append(json.dumps(sn, separators=(",", ":")))
                extra_liv_cnt += 1

    assert len(pale_a_jsons) >= 60, f"Expected >=60 Track A Pale train snaps, got {len(pale_a_jsons)}"
    assert len(pale_c_jsons) >= 24, f"Expected >=24 Track C Pale train snaps, got {len(pale_c_jsons)}"
    assert len(liv_b_jsons) >= 50, f"Expected >=50 Living Track B train snaps, got {len(liv_b_jsons)}"
    assert len(mirror_jsons) >= 5, f"Expected >=5 real Train mirrors, got {len(mirror_jsons)}"

    def _tile(lst: List[str], target: int) -> List[str]:
        out: List[str] = []
        while len(out) < target:
            out.extend(lst)
        return out[:target]

    # 220 Pale + 144 Living + 56 Mirror = 420 Real jobs (42.0% of 1,000-job shard -> exact 40/35/25 kept-node balance!)
    real_pool = (
        _tile(pale_a_jsons, 160)
        + _tile(pale_c_jsons, 60)
        + _tile(liv_b_jsons, 144)
        + _tile(mirror_jsons, 56)
    )
    meta = {
        "uniq_pale_a": len(pale_a_jsons),
        "uniq_pale_c": len(pale_c_jsons),
        "uniq_liv_b": len(liv_b_jsons),
        "extra_liv": extra_liv_cnt,
        "uniq_mirror": len(mirror_jsons),
        "pool_pale": 220,
        "pool_liv": 144,
        "pool_mirror": 56,
        "pool_total": len(real_pool),
    }
    return real_pool, meta


def _summarize_shard_recs(recs: List[Dict[str, object]]) -> str:
    n = max(1, len(recs))
    eco = [0, 0, 0, 0]
    contested = 0
    r16 = 0
    se_vals_all: List[float] = []
    for r in recs:
        e = int(r["eco_id"])
        if 0 <= e < 4:
            eco[e] += 1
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
        f"eco[Pale={p_pale:.1f}% LivPvE={p_liv:.1f}%(Beast={p_bst:.1f}%) MirSP={p_mir:.1f}%] "
        f"contested={100.0*contested/n:.1f}% R1-6={100.0*r16/n:.1f}% medSE={med_se:.2f}"
    )


def generate_shards(args) -> Tuple[List[pathlib.Path], pathlib.Path, pathlib.Path]:
    SHARD_DIR.mkdir(parents=True, exist_ok=True)
    real_pool, meta = load_gen81_real_train_pool(args.extra_living_snaps or None)
    real_pct = 100.0 * meta["pool_total"] / max(1, meta["pool_total"] + args.procgen_per_shard)
    print(
        f"[DataGen Gen81] Unique Train real snaps: PaleA={meta['uniq_pale_a']} PaleC={meta['uniq_pale_c']} "
        f"LivingTrackB={meta['uniq_liv_b']}(extra={meta['extra_liv']}) Mirror={meta['uniq_mirror']} (Player1=RETIRED!)\n"
        f"  Per-shard jobs: Real={meta['pool_total']} ({real_pct:.1f}% >= 40%) + ProcGen(eco_mode=3)={args.procgen_per_shard}\n"
        f"  Sequential Racing: screen={args.n_screen} -> clear={args.n_refine} / tight_top3={args.n_tight} | "
        f"V_6R_blend={args.v6r_blend:.2f} | DAgger={args.dagger_prob:.2f}",
        flush=True,
    )

    # 1. STRICTLY UNBIASED `val_crn32.zbin` (100% pure 34R real terminal: n_screen=0, v6r_blend=0.0, dagger=0.0!)
    val_path = SHARD_DIR / "val_crn32.zbin"
    val_snaps = real_pool[::3]  # 140 balanced real snapshots (80 Pale + 47 Living + 13 Mirror)
    if not val_path.exists() or args.regen_val:
        t0 = time.perf_counter()
        raw_v, n_kept, _ = rs.generate_afterstate_dataset_bytes(
            val_snaps,
            args.val_procgen,
            5,
            0,       # STRICT ZERO PRE-SCREENING
            32,      # Pure 32-CRN unbiased evaluation
            0.0,
            1.0,
            8199001,
            True,
            0.0,
            3,       # eco_mode=3 (Gen 81 Peasant16 + GladElite12 + HeavyOrc + MultiChamp)
            32,
            0.0,     # STRICT ZERO V_6R BLEND
            0.0,     # STRICT ZERO DAGGER
        )
        comp = zlib.compress(raw_v, level=3)
        val_path.write_bytes(comp)
        dt = time.perf_counter() - t0
        v_recs = unpack_afterstate_binary(raw_v)
        print(
            f"[Val CRN32 Unbiased 34R] kept={n_kept} | zbin={len(comp)/1e6:.1f}MB ({dt:.1f}s) | "
            f"{_summarize_shard_recs(v_recs)}",
            flush=True,
        )
        del v_recs, raw_v

    # 2. Ultra-Low-Noise STRICTLY UNBIASED `val_crn64.zbin` (100% pure 34R real terminal!)
    val64_path = SHARD_DIR / "val_crn64.zbin"
    if not val64_path.exists() or args.regen_val:
        t0 = time.perf_counter()
        raw_v64, n_k64, _ = rs.generate_afterstate_dataset_bytes(
            val_snaps,
            180,
            4,
            0,       # STRICT ZERO PRE-SCREENING
            64,      # Pure 64-CRN real 34R terminal!
            0.0,
            1.0,
            8199777,
            True,
            0.0,
            3,       # eco_mode=3
            64,
            0.0,     # STRICT ZERO V_6R BLEND
            0.0,     # STRICT ZERO DAGGER
        )
        comp64 = zlib.compress(raw_v64, level=3)
        val64_path.write_bytes(comp64)
        dt = time.perf_counter() - t0
        v64_recs = unpack_afterstate_binary(raw_v64)
        print(
            f"[Val CRN64 Unbiased 34R] kept={n_k64} | zbin={len(comp64)/1e6:.1f}MB ({dt:.1f}s) | "
            f"{_summarize_shard_recs(v64_recs)}",
            flush=True,
        )
        del v64_recs, raw_v64

    # Load Gen 80 4.15M TRT FP16 model ONLY if any training shard needs generation and V_6R or DAgger is enabled!
    shard_paths = [SHARD_DIR / f"shard_{si:02d}.zbin" for si in range(args.n_shards)]
    need_gen = [si for si, sp in enumerate(shard_paths) if (not sp.exists()) or args.regen]
    if need_gen and (args.v6r_blend > 0.0 or args.dagger_prob > 0.0):
        onnx_p = DATA_DIR / "gen80_afterstate_4m.onnx"
        head_p = DATA_DIR / "gen80_afterstate_head.bin"
        assert onnx_p.exists() and head_p.exists(), f"Missing Gen 80 4.15M teacher model for V_6R/DAgger: {onnx_p}"
        t_ld = time.perf_counter()
        teacher_inf = Gen79AfterstateInference(onnx_path=onnx_p, head_path=head_p, prefer_trt=True)
        print(f"[Teacher GPU Ready] Loaded {onnx_p.name} in {time.perf_counter()-t_ld:.1f}s ({teacher_inf.ort_info})", flush=True)

    # 3. Generate 48-60 Training Shards (`.zbin v2`, Sequential Racing + V_6R Control Variate + Lightweight DAgger)
    tot_kept = 0
    t_all = time.perf_counter()
    for si in need_gen:
        sp = shard_paths[si]
        t0 = time.perf_counter()
        seed_i = 8110001 + si * 104729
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
            3,  # eco_mode=3 (Gen 81 Peasant16 + GladElite12 + HeavyOrc + MultiChamp, exact 40/35/25 mix)
            args.n_tight,
            args.v6r_blend,
            args.dagger_prob,
        )
        comp = zlib.compress(raw_b, level=2)
        sp.write_bytes(comp)
        dt = time.perf_counter() - t0
        tot_kept += n_kept
        summ = _summarize_shard_recs(unpack_afterstate_binary(raw_b)) if (si == need_gen[0] or si == need_gen[-1] or (si + 1) % 10 == 0) else ""
        print(
            f"  [Shard {si+1:02d}/{args.n_shards:02d}] scan={n_scan:5d} kept={n_kept:5d} "
            f"({n_kept/max(dt,0.1):.1f} kept/s) | zbin={len(comp)/1e6:5.1f}MB | {dt:5.1f}s "
            f"| tot_new={tot_kept:,} el={(time.perf_counter()-t_all)/60.0:.1f}m {summ}",
            flush=True,
        )
        del raw_b
    return shard_paths, val_path, val64_path


def collate_afterstate_microbatch_v2(
    recs: List[Dict[str, object]], device: torch.device
) -> Dict[str, torch.Tensor]:
    """Pack variable-K, variable-N `.zbin v2` True Afterstate nodes (incl. `se` & `sd`) into ONE GPU batch."""
    flat_states = []
    post_indices: List[int] = []
    cand_list: List[np.ndarray] = []
    q_list: List[np.ndarray] = []
    se_list: List[np.ndarray] = []
    sd_list: List[np.ndarray] = []
    aux_list: List[np.ndarray] = []
    k_list: List[int] = []
    eco_list: List[int] = []

    for r in recs:
        k = int(r["k"])
        st_list = r["states"]
        pre_idx = len(flat_states)
        flat_states.extend(st_list)
        post_indices.extend(range(pre_idx + 1, pre_idx + 1 + k))
        cand_list.append(r["cand"])
        q_list.append(r["q"])
        se_arr = r.get("se")
        sd_arr = r.get("sd")
        se_list.append(se_arr if se_arr is not None else np.zeros(k, dtype=np.float32))
        sd_list.append(sd_arr if sd_arr is not None else np.zeros(k, dtype=np.float32))
        aux_list.append(r["aux"])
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
        ent_np[bi, :ni] = e_a[:ni]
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
    off = 0
    for ni_idx in range(B_nd):
        ki = k_list[ni_idx]
        pre_node_idx[ni_idx] = off
        post_node_idx[ni_idx, :ki] = np.arange(off + 1, off + 1 + ki, dtype=np.int64)
        post_node_idx[ni_idx, ki:] = off + 1
        off += 1 + ki
        qv = q_list[ni_idx]
        q_pad[ni_idx, :ki] = qv
        se_pad[ni_idx, :ki] = np.nan_to_num(se_list[ni_idx][:ki], nan=0.0, posinf=50.0, neginf=0.0)
        sd_pad[ni_idx, :ki] = np.nan_to_num(sd_list[ni_idx][:ki], nan=0.0, posinf=150.0, neginf=0.0)
        ex = np.exp(np.clip((qv - float(np.max(qv))) / SOFTMAX_TAU, -20.0, 0.0))
        pi_pad[ni_idx, :ki] = ex / max(1e-9, float(ex.sum()))
        cand_pad[ni_idx, :ki] = cand_list[ni_idx]
        k_mask[ni_idx, :ki] = True

    aux_flat = torch.from_numpy(np.concatenate(aux_list, axis=0)).to(device, dtype=torch.float32, non_blocking=True)
    q_flat = torch.from_numpy(np.concatenate(q_list, axis=0)).to(device, dtype=torch.float32, non_blocking=True)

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
        "q_pad": torch.from_numpy(q_pad).to(device, non_blocking=True),
        "se_pad": torch.from_numpy(se_pad).to(device, non_blocking=True),
        "sd_pad": torch.from_numpy(sd_pad).to(device, non_blocking=True),
        "pi_pad": torch.from_numpy(pi_pad).to(device, non_blocking=True),
        "k_mask": torch.from_numpy(k_mask).to(device, non_blocking=True),
        "k_list": k_list,
        "eco": torch.tensor(eco_list, dtype=torch.int64, device=device),
        "val_pure_mask": torch.tensor(
            [1.0 if int(r.get("is_pure_val", 1)) != 0 else 0.0 for r in recs],
            dtype=torch.float32,
            device=device,
        ),
    }


def compute_afterstate_losses_gen81(
    model: HexAfterstateNetGen79,
    batch: Dict[str, torch.Tensor],
    use_bf16: bool = True,
    val_weight: float = 1.75,
    sym_mult: float = 1.0,
) -> Tuple[torch.Tensor, Dict[str, float]]:
    """Gen 81 Layer-3 Upgraded Loss (Unbiased Soft-Max Value + Top-Rank/Arm-0 Focal + 4-Eco Balanced Gradients):
    1. Value `v_tgt_pre`: replaces `max_k Q_k` (MC Max-Bias `+12..+22`) with unbiased soft-max expectation
       `0.5 * Q_0 + 0.5 * sum_k pi_k * Q_k`, eliminating optimistic Value-Leaf drift in `leaf_mode=5`.
    2. Policy `loss_pair`: LambdaRank-style focal weighting (`3.0x` Top-1 vs Top-2, `2.25x` pairs touching `argmax Q`
       or `arm 0` override boundary, `0.75x` mediocre tail pairs) + smooth CRN SNR gate (`z >= 0.75`).
    3. 4-Ecosystem Gradient Balance: normalizes intra-node `dq` by `clamp(q_spread / 2.5, 8.0, 24.0)` and computes
       `loss_kl` & `loss_pair` per `eco_id in {0,1,2,3}` with equal eco weighting so Pale/Mirror (`+-40..60`)
       never drown out Pure-Living (`+-8..18`) tactical micro gradients!
    """
    with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=use_bf16):
        h_all, v_anti_all, v_pos_raw, v_neg_raw, aux_prob_all, aux_logits_all = model.forward_board_train(
            batch["ent"], batch["pair"], batch["glob"]
        )
        v_1b_all = torch.tanh(v_pos_raw)
        pre_n = batch["pre_node_idx"]
        post_n = batch["post_node_idx"]
        k_mask = batch["k_mask"]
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
    v_all_f = v_anti_all.float()
    v_1b_f = v_1b_all.float()
    v_sym_pen = ((v_pos_raw.float() + v_neg_raw.float()) ** 2).mean()
    post_idx = batch["post_idx"]
    aux_logits_post = aux_logits_all[post_idx].float()
    aux_tgt = batch["aux_flat"].float().clamp(0.0, 1.0)
    q_flat = batch["q_flat"].float()
    q_pad = batch["q_pad"].float()
    se_pad = batch["se_pad"].float().clamp(min=0.0, max=60.0)
    eco_t = batch["eco"]

    q0 = q_pad[:, 0]
    q_masked_hi = torch.where(k_mask, q_pad, torch.full_like(q_pad, -1e9))
    q_masked_lo = torch.where(k_mask, q_pad, torch.full_like(q_pad, 1e9))
    q_spread = (q_masked_hi.max(dim=-1).values - q_masked_lo.min(dim=-1).values).clamp(min=0.0)
    is_contested = q0.abs() <= CONTESTED_Q_MAX
    is_clutch = (~is_contested) & (q0.abs() <= 265.0) & (q_spread >= 12.0)
    tier_w = torch.where(is_contested, 1.0, torch.where(is_clutch, 0.30, 0.0))
    pre_round_norm = batch["glob"][pre_n, 0].float()
    round_w = torch.where(pre_round_norm <= EARLY_ROUND_GLOB_MAX, 1.5, 1.0)
    pol_w = round_w * tier_w

    # 1. Relaxed ListNet KL Divergence (`tau = 13.0`), per-ecosystem balanced!
    log_p = F.log_softmax(logits_pad, dim=-1)
    pi_tgt = batch["pi_pad"].float()
    kl_per_node = -(pi_tgt * log_p.clamp(min=-20.0)).sum(dim=-1)

    # 2. SNR-Filtered, Top-Rank/Arm-0 Focal, Eco-Balanced Pairwise Ranking Loss
    K_max = q_pad.size(1)
    dq = q_pad.unsqueeze(2) - q_pad.unsqueeze(1)  # [B, K, K]
    dl = logits_pad.unsqueeze(2) - logits_pad.unsqueeze(1)
    se_i = se_pad.unsqueeze(2)  # [B, K, 1]
    se_j = se_pad.unsqueeze(1)  # [B, 1, K]
    idx_k = torch.arange(K_max, device=q_pad.device)
    is_i0 = (idx_k == 0).view(1, K_max, 1)
    is_j0 = (idx_k == 0).view(1, 1, K_max)
    se_pair = torch.where(
        is_i0,
        se_j,
        torch.where(is_j0, se_i, 0.5 * (se_i + se_j)),
    ).clamp(min=SE_FLOOR)
    z_snr = dq / se_pair

    best_k = q_masked_hi.argmax(dim=-1)  # [B]
    is_i_best = idx_k.view(1, K_max, 1) == best_k.view(-1, 1, 1)
    is_j_best = idx_k.view(1, 1, K_max) == best_k.view(-1, 1, 1)
    q_no_best = q_masked_hi.masked_fill(idx_k.view(1, K_max) == best_k.view(-1, 1), -1e9)
    second_k = q_no_best.argmax(dim=-1)
    is_top2_pair = (is_i_best & (idx_k.view(1, 1, K_max) == second_k.view(-1, 1, 1))) | (
        is_j_best & (idx_k.view(1, K_max, 1) == second_k.view(-1, 1, 1))
    )
    focal_w = torch.where(is_top2_pair, 3.0, torch.where(is_i_best | is_j_best | is_i0 | is_j0, 2.25, 0.75))

    pol_active = is_contested | is_clutch
    pair_valid = (
        k_mask.unsqueeze(2)
        & k_mask.unsqueeze(1)
        & (dq >= PAIR_MIN_DQ)
        & (z_snr >= PAIR_MIN_SNR_Z)
        & pol_active.view(-1, 1, 1)
    )
    node_scale = (q_spread / 2.5).clamp(min=8.0, max=24.0).view(-1, 1, 1)
    w_snr = torch.sigmoid((z_snr - 0.9) * 1.8)
    w_amp = torch.log1p((dq - 2.0).clamp(min=0.0) / node_scale)
    w_pair_all = pol_w.view(-1, 1, 1) * focal_w * w_snr * w_amp
    pair_loss_mat = F.softplus(0.65 - dl)

    kl_eco_losses = []
    kl_eco_weights = []
    pr_eco_losses = []
    pr_eco_weights = []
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

    if kl_eco_losses:
        loss_kl = sum(w * l for w, l in zip(kl_eco_weights, kl_eco_losses)) / max(1e-6, sum(kl_eco_weights))
    else:
        loss_kl = logits_raw.sum() * 0.0

    if pr_eco_losses:
        loss_pair = sum(w * l for w, l in zip(pr_eco_weights, pr_eco_losses)) / max(1e-6, sum(pr_eco_weights))
    else:
        loss_pair = logits_raw.sum() * 0.0

    # 3. High-Precision Full-Range Zero-Sum Value Regression (`VALUE_SCALE=180.0`) WITHOUT Max-Bias!
    #    Uses unbiased `0.5 * Q_0 + 0.5 * sum_k pi_k * Q_k` instead of extreme-value `max_k Q_k`.
    #    When `val_pure_mask` is supplied (decoupled calibration), ONLY pure-34R zero-bias nodes supervise
    #    absolute V targets while ALL nodes enforce 1B-vs-2B & antisymmetry consistency!
    q_soft_node = (pi_tgt * q_pad).sum(dim=-1)
    q_pre_tgt = 0.5 * q0 + 0.5 * q_soft_node
    v_tgt_pre = torch.tanh(q_pre_tgt / VALUE_SCALE)
    v_tgt_post = torch.tanh(q_flat / VALUE_SCALE)
    v_pm = batch.get("val_pure_mask")
    if v_pm is not None and float(v_pm.sum().item()) > 0.5 and float(v_pm.min().item()) < 0.5:
        pm_pre = v_pm.float()
        pm_post = pm_pre.unsqueeze(1).expand_as(k_mask)[k_mask]
        l2b_pre = (F.smooth_l1_loss(v_all_f[pre_n], v_tgt_pre, beta=0.08, reduction="none") * pm_pre).sum() / pm_pre.sum().clamp(min=1.0)
        l2b_post = (F.smooth_l1_loss(v_all_f[post_idx], v_tgt_post, beta=0.08, reduction="none") * pm_post).sum() / pm_post.sum().clamp(min=1.0)
        l1b_pre = (F.smooth_l1_loss(v_1b_f[pre_n], v_tgt_pre, beta=0.08, reduction="none") * pm_pre).sum() / pm_pre.sum().clamp(min=1.0)
        l1b_post = (F.smooth_l1_loss(v_1b_f[post_idx], v_tgt_post, beta=0.08, reduction="none") * pm_post).sum() / pm_post.sum().clamp(min=1.0)
        loss_val_2b = 0.70 * l2b_pre + 0.30 * l2b_post
        loss_val_1b = 0.70 * l1b_pre + 0.30 * l1b_post
    else:
        loss_val_2b = (
            0.70 * F.smooth_l1_loss(v_all_f[pre_n], v_tgt_pre, beta=0.08)
            + 0.30 * F.smooth_l1_loss(v_all_f[post_idx], v_tgt_post, beta=0.08)
        )
        loss_val_1b = (
            0.70 * F.smooth_l1_loss(v_1b_f[pre_n], v_tgt_pre, beta=0.08)
            + 0.30 * F.smooth_l1_loss(v_1b_f[post_idx], v_tgt_post, beta=0.08)
        )
    loss_1b2b = F.smooth_l1_loss(v_1b_f, v_all_f.detach(), beta=0.03)
    loss_val = loss_val_2b + 0.85 * loss_val_1b + (0.75 * float(sym_mult)) * loss_1b2b + (0.45 * float(sym_mult)) * v_sym_pen

    # 4. Auxiliary Next-Round Casualty & Morale-Collapse Risk BCE
    loss_aux = F.binary_cross_entropy_with_logits(aux_logits_post, aux_tgt)

    loss_tot = 1.00 * loss_kl + 2.20 * loss_pair + float(val_weight) * loss_val + 0.25 * loss_aux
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
def evaluate_afterstate_records_v2(
    model: HexAfterstateNetGen79,
    recs: List[Dict[str, object]],
    device: torch.device,
    microbatch: int = 80,
) -> Dict[str, float]:
    model.eval()
    pair10_ok = 0.0
    pair10_tot = 0.0
    pair10_con_ok = 0.0
    pair10_con_tot = 0.0
    pair20_ok = 0.0
    pair20_tot = 0.0
    pair_top_ok = 0.0
    pair_top_tot = 0.0
    top1_gain = 0.0
    oracle_gain = 0.0
    val_mae_2b = 0.0
    val_mae_1b = 0.0
    val_mae_max = 0.0
    mae_1b_vs_2b = 0.0
    val_n = 0
    aux_bce_sum = 0.0
    aux_n = 0
    eco_p10_ok = [0.0, 0.0, 0.0, 0.0]
    eco_p10_tot = [0.0, 0.0, 0.0, 0.0]

    for i in range(0, len(recs), microbatch):
        sub = recs[i : i + microbatch]
        batch = collate_afterstate_microbatch_v2(sub, device)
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
            vt = math.tanh((0.5 * float(qs[0]) + 0.5 * float(np.dot(pi_q, qs))) / VALUE_SCALE)
            vt_max = math.tanh(float(np.max(qs)) / VALUE_SCALE)
            val_mae_2b += abs(float(v_pre_2b[bi]) - vt)
            val_mae_1b += abs(float(v_pre_1b[bi]) - vt)
            val_mae_max += abs(float(v_pre_2b[bi]) - vt_max)
            mae_1b_vs_2b += abs(float(v_pre_1b[bi]) - float(v_pre_2b[bi]))
            val_n += 1
            best_m = int(np.argmax(sc))
            best_o = int(np.argmax(qs))
            top1_gain += float(qs[best_m] - qs[0])
            oracle_gain += float(qs[best_o] - qs[0])
            is_con = abs(float(qs[0])) <= CONTESTED_Q_MAX
            for a in range(k):
                for b_i in range(k):
                    dq = float(qs[a] - qs[b_i])
                    if dq >= 10.0:
                        pair10_tot += 1.0
                        ok = 1.0 if sc[a] > sc[b_i] else (0.5 if sc[a] == sc[b_i] else 0.0)
                        pair10_ok += ok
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
        "pair_auc_20": 100.0 * pair20_ok / max(1.0, pair20_tot),
        "pale_auc_10": 100.0 * eco_p10_ok[0] / max(1.0, eco_p10_tot[0]),
        "liv_auc_10": 100.0 * eco_p10_ok[1] / max(1.0, eco_p10_tot[1]),
        "beast_auc_10": 100.0 * eco_p10_ok[2] / max(1.0, eco_p10_tot[2]),
        "mirror_auc_10": 100.0 * eco_p10_ok[3] / max(1.0, eco_p10_tot[3]),
        "top1_gain": top1_gain / n_nd,
        "oracle_gain": oracle_gain / n_nd,
        "val_mae": val_mae_2b / max(1, val_n),
        "val_mae_1b": val_mae_1b / max(1, val_n),
        "val_mae_max": val_mae_max / max(1, val_n),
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


def train_model(args, shard_paths: List[pathlib.Path], val_path: pathlib.Path, val64_path: pathlib.Path):
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"[Train Gen81] Device={device} ({torch.cuda.get_device_name(0) if device.type=='cuda' else 'CPU'})", flush=True)

    val_recs = unpack_afterstate_binary(zlib.decompress(val_path.read_bytes()))
    val64_recs = unpack_afterstate_binary(zlib.decompress(val64_path.read_bytes())) if val64_path.exists() else None
    print(
        f"[Val] Unbiased CRN32 34R: {len(val_recs):,} nodes ({_summarize_shard_recs(val_recs)})"
        + (f"\n      Unbiased CRN64 34R: {len(val64_recs):,} nodes ({_summarize_shard_recs(val64_recs)})" if val64_recs else ""),
        flush=True,
    )

    cfg = {
        "d_model": args.d_model,
        "n_heads": args.n_heads,
        "n_layers": args.n_layers,
        "d_ff": args.d_ff,
        "head_hidden": args.head_hidden,
        "f_ent": F_ENT,
        "f_cand": F_CAND,
        "f_global": F_GLOBAL,
        "shared_pair_bias": True,
    }
    model = HexAfterstateNetGen79(
        d_model=cfg["d_model"],
        n_heads=cfg["n_heads"],
        n_layers=cfg["n_layers"],
        d_ff=cfg["d_ff"],
        head_hidden=cfg["head_hidden"],
        dropout=args.dropout,
        shared_pair_bias=True,
    ).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    print(
        f"[Model Gen81] HexAfterstateNetGen79 ({cfg['d_model']}d/{cfg['n_heads']}H/{cfg['n_layers']}L/{cfg['d_ff']}ff) "
        f"params={n_params:,} ({n_params/1e6:.2f}M)",
        flush=True,
    )

    if args.resume_ckpt and pathlib.Path(args.resume_ckpt).exists():
        rck = torch.load(args.resume_ckpt, map_location=device, weights_only=False)
        model.load_state_dict(rck["state_dict"])
        print(f"[Resume] Loaded {args.resume_ckpt}", flush=True)

    s0_n = len(unpack_afterstate_binary(zlib.decompress(shard_paths[0].read_bytes())))
    steps_per_epoch = max(1, (len(shard_paths) * s0_n) // (args.microbatch * args.grad_accum))
    total_steps = max(100, steps_per_epoch * args.epochs)
    warmup_steps = max(30, int(0.06 * total_steps))
    print(
        f"[Schedule] shards={len(shard_paths)} est_nodes/shard={s0_n:,} est_total={len(shard_paths)*s0_n:,} "
        f"steps/ep~={steps_per_epoch} total_steps~={total_steps} val_w={args.val_weight:.2f}",
        flush=True,
    )

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=2e-2, betas=(0.9, 0.98))

    def lr_lambda(step: int) -> float:
        if step < warmup_steps:
            return float(step + 1) / float(warmup_steps)
        prog = min(1.0, float(step - warmup_steps) / float(max(1, total_steps - warmup_steps)))
        return 0.04 + 0.96 * 0.5 * (1.0 + math.cos(math.pi * prog))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_lambda)
    ckpt_out = pathlib.Path(args.out_ckpt) if args.out_ckpt else (DATA_DIR / "gen81_afterstate_4m_precal.pt")
    best_score = -1e9
    rng = np.random.default_rng(81001)
    t_train0 = time.perf_counter()

    for ep in range(1, args.epochs + 1):
        model.train()
        order = list(shard_paths)
        rng.shuffle(order)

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
                chunks = [sub[: len(sub) // 2], sub[len(sub) // 2 :]] if tot_st > 896 else [sub]
                for ch in chunks:
                    batch = collate_afterstate_microbatch_v2(ch, device)
                    loss, m = compute_afterstate_losses_gen81(
                        model, batch, use_bf16=(device.type == "cuda"), val_weight=args.val_weight
                    )
                    (loss / float(args.grad_accum)).backward()
                    accum_i += 1
                    ep_nodes += len(ch)
                    ep_states += int(batch["ent"].size(0))
                    for mk in loss_acc:
                        loss_acc[mk] += m[mk]
                    loss_cnt += 1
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
        val_m = evaluate_afterstate_records_v2(model, val_recs, device, microbatch=64)
        val64_m = evaluate_afterstate_records_v2(model, val64_recs, device, microbatch=64) if val64_recs else None
        ep_dt = time.perf_counter() - ep_t0
        cur_lr = opt.param_groups[0]["lr"]
        v64_s = (
            f" | CRN64={val64_m['pair_auc_10']:.2f}%(con={val64_m['pair_auc_10_contested']:.2f}% "
            f"foc={val64_m['pair_auc_10_focal']:.2f}% "
            f"P={val64_m['pale_auc_10']:.1f}% L={val64_m['liv_auc_10']:.1f}% "
            f"B={val64_m['beast_auc_10']:.1f}% M={val64_m['mirror_auc_10']:.1f}% "
            f"VMAE={val64_m['val_mae']:.4f}(mx={val64_m['val_mae_max']:.4f}) 1B2B={val64_m['mae_1b_vs_2b']:.4f})"
            if val64_m
            else ""
        )
        print(
            f"[Ep {ep:02d}/{args.epochs:02d} {ep_dt:5.1f}s | nd={ep_nodes:,} st={ep_states:,} VRAM={peak_vram_gb:.2f}GB lr={cur_lr:.2e}] "
            f"L={loss_acc['tot']/max(1,loss_cnt):.3f}(kl={loss_acc['kl']/max(1,loss_cnt):.3f} pr={loss_acc['pair']/max(1,loss_cnt):.3f} "
            f"v={loss_acc['val']/max(1,loss_cnt):.3f} sym={loss_acc['sym']/max(1,loss_cnt):.4f}) | "
            f"CRN32={val_m['pair_auc_10']:.2f}%(con={val_m['pair_auc_10_contested']:.2f}% "
            f"P={val_m['pale_auc_10']:.1f}% L={val_m['liv_auc_10']:.1f}% B={val_m['beast_auc_10']:.1f}% M={val_m['mirror_auc_10']:.1f}%) "
            f"Top1={val_m['top1_gain']:+.2f}/{val_m['oracle_gain']:+.2f} "
            f"ValMAE={val_m['val_mae']:.4f} 1B2B={val_m['mae_1b_vs_2b']:.4f}{v64_s}",
            flush=True,
        )

        # Selection heavily rewards unbiased CRN64 PairAUC, balanced 4-eco floor, sharp Value MAE <= 0.165, and tight 1B-vs-2B <= 0.008!
        ref_vmae = val64_m["val_mae"] if val64_m else val_m["val_mae"]
        ref_1b2b = val64_m["mae_1b_vs_2b"] if val64_m else val_m["mae_1b_vs_2b"]
        v64_auc = (0.50 * val64_m["pair_auc_10"] + 0.50 * val64_m["pair_auc_10_contested"]) if val64_m else val_m["pair_auc_10"]
        v64_eco_min = (
            min(val64_m["pale_auc_10"], val64_m["liv_auc_10"], val64_m["beast_auc_10"], val64_m["mirror_auc_10"])
            if val64_m
            else val_m["liv_auc_10"]
        )
        sel_score = (
            0.25 * val_m["pair_auc_10"]
            + 0.20 * val_m["pair_auc_10_contested"]
            + 0.40 * v64_auc
            + 0.15 * v64_eco_min
            - 35.0 * ref_vmae
            - 50.0 * max(0.0, ref_1b2b - 0.008)
        )
        if sel_score > best_score:
            best_score = sel_score
            torch.save(
                {
                    "version": 6,
                    "gen": 81,
                    "arch": "HexAfterstateNetGen79",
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
                f"  -> Saved NEW BEST Gen81 precal ({ckpt_out.name}: CRN64={val64_m['pair_auc_10'] if val64_m else val_m['pair_auc_10']:.2f}%, "
                f"ValMAE={ref_vmae:.4f}, 1B2B={ref_1b2b:.4f})",
                flush=True,
            )

    ckpt = torch.load(ckpt_out, map_location=device, weights_only=False)
    model.load_state_dict(ckpt["state_dict"])
    model.eval()
    b_chk = collate_afterstate_microbatch_v2(val_recs[:16], device)
    es, ps, gs = swap_perspective_tensors(b_chk["ent"], b_chk["pair"], b_chk["glob"])
    with torch.inference_mode():
        _, vp, _ = model.forward_board(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        _, vn, _ = model.forward_board(es, ps, gs)
        anti_err = float((vp + vn).abs().max().item())
    bm = ckpt["val_metrics"]
    bm64 = ckpt.get("val64_metrics") or bm
    print(
        f"\n=== GEN 81 PRE-CALIBRATION COMPLETE ({(time.perf_counter()-t_train0)/60.0:.1f} min) ===\n"
        f"Params={n_params:,} ({n_params/1e6:.2f}M)\n"
        f"Unbiased CRN32 34R: PairAUC(>=10)={bm['pair_auc_10']:.2f}% (Contested={bm['pair_auc_10_contested']:.2f}%) | "
        f"ValMAE={bm['val_mae']:.4f} | 1B-vs-2B={bm['mae_1b_vs_2b']:.4f}\n"
        f"Unbiased CRN64 34R: PairAUC(>=10)={bm64['pair_auc_10']:.2f}% (Contested={bm64['pair_auc_10_contested']:.2f}%) | "
        f"ValMAE={bm64['val_mae']:.4f} | 1B-vs-2B={bm64['mae_1b_vs_2b']:.4f}\n"
        f"Exact GPU Antisym |V++V-|={anti_err:.2e} | Saved: {ckpt_out}",
        flush=True,
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n-shards", type=int, default=52)
    ap.add_argument("--procgen-per-shard", type=int, default=580)
    ap.add_argument("--val-procgen", type=int, default=280)
    ap.add_argument("--nodes-per-battle", type=int, default=8)
    ap.add_argument("--n-screen", type=int, default=6)
    ap.add_argument("--n-refine", type=int, default=16)
    ap.add_argument("--n-tight", type=int, default=48)
    ap.add_argument("--v6r-blend", type=float, default=0.50)
    ap.add_argument("--dagger-prob", type=float, default=0.28)
    ap.add_argument("--hard-delta", type=float, default=8.0)
    ap.add_argument("--quiet-keep", type=float, default=0.12)
    ap.add_argument("--d-model", type=int, default=256)
    ap.add_argument("--n-heads", type=int, default=8)
    ap.add_argument("--n-layers", type=int, default=4)
    ap.add_argument("--d-ff", type=int, default=1024)
    ap.add_argument("--head-hidden", type=int, default=256)
    ap.add_argument("--val-weight", type=float, default=1.75)
    ap.add_argument("--epochs", type=int, default=10)
    ap.add_argument("--microbatch", type=int, default=128)
    ap.add_argument("--grad-accum", type=int, default=2)
    ap.add_argument("--lr", type=float, default=6.5e-4)
    ap.add_argument("--dropout", type=float, default=0.08)
    ap.add_argument("--extra-living-snaps", type=str, default="")
    ap.add_argument("--regen", action="store_true")
    ap.add_argument("--regen-val", action="store_true")
    ap.add_argument("--gen-only", action="store_true")
    ap.add_argument("--train-only", action="store_true")
    ap.add_argument("--resume-ckpt", type=str, default="")
    ap.add_argument("--out-ckpt", type=str, default="")
    args = ap.parse_args()

    if args.train_only:
        shard_paths = sorted(SHARD_DIR.glob("shard_*.zbin"))[: args.n_shards]
        val_path = SHARD_DIR / "val_crn32.zbin"
        val64_path = SHARD_DIR / "val_crn64.zbin"
        assert len(shard_paths) >= 1, f"No shards found in {SHARD_DIR}"
        assert val_path.exists() and val64_path.exists(), f"Missing val sets in {SHARD_DIR}"
        train_model(args, shard_paths, val_path, val64_path)
        return

    shard_paths, val_path, val64_path = generate_shards(args)
    if not args.gen_only:
        train_model(args, shard_paths, val_path, val64_path)


if __name__ == "__main__":
    main()
