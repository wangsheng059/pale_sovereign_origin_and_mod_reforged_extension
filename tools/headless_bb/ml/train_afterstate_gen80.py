#!/usr/bin/env python3
"""Gen 80 Phase 2: ~4.0M Unified Single-Track 1B True Afterstate Training + 24-32 CRN High-SNR DataGen.

Key Gen 80 Upgrades (Zero Mixing with Old Asymmetric-Q Shards):
  1. Retire `Player 1 TEST 1.sav`: Real Train snapshots strictly come from Track A Pale (80) + Track C Early Pale (32)
     + NEW Representative Pure-Living Track B (50) + Real Train Mirrors (`s606..s1010`), ZERO Player 1, ZERO Holdout,
     ZERO Track D, ZERO Blind! Net pool: >=40% real snapshots, ~40% Pure-Living PvE / ~35% Pale PvE / ~25% Self-Play Mirror.
  2. Unbiased `val_crn32` (`n_screen=0, n_refine=32`, zero pre-screening -> zero winner's curse) + pure sample-split
     Stage-B `n_refine=28` CRN training shards with 50% Plan A + 50% `REGIME_ENEMY_AGGRO` opponent mix and `max_rounds=34`.
  3. Slim ~4.0M Single-Track 1B Architecture (`d_model=256, n_heads=8, n_layers=4, d_ff=1024, head_hidden=256`) targeting
     RTX 4090 TRT FP16 `N=32 B=64 <= 1.5 ms` and `N=64 B=128 <= 5.0 ms` so ALL ecosystems run full-depth 2-6 ply priors.
  4. Upgraded Layer-3 Objective aligned with strictly zero-sum `Q_sym` (`[-305, +305]`):
     - `VALUE_SCALE = 180.0` (exact parity with `search.rs::value_to_bb_score`)
     - Soft teacher softmax temperature relaxed `tau = 13.0` (`[12.0, 14.0]`)
     - Pairwise ranking SNR threshold raised `dq >= 8.0` (kills MC noise flips)
     - Policy/Value split supervision: `loss_kl + loss_pair` ONLY on contested states (`|Q_0| <= 160.0`) with `1.5x` weight
       on decisive `R1-R6` clash turns (`pre_glob[0] <= 6.5/15.0`); `loss_val` on ALL states (contested + blowouts) with
       exact 2B antisym target + `0.10*(v_pos+v_neg)^2` symmetry anchor + native 1B `tanh(v_pos)` parity anchor!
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
from typing import Dict, List, Tuple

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
    HexAfterstateNetGen79,
    reconstruct_pair_from_compact,
    swap_perspective_tensors,
    unpack_afterstate_binary,
)

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
SHARD_DIR = DATA_DIR / "_tmp_g80_shards"
VALUE_SCALE = 180.0
SOFTMAX_TAU = 13.0
PAIR_MIN_DQ = 8.0
CONTESTED_Q_MAX = 160.0
EARLY_ROUND_GLOB_MAX = 6.5 / 15.0  # R1-R6 (`glob[0] = min(1.5, round / 15.0)`)


def load_gen80_real_train_pool() -> Tuple[List[str], Dict[str, int]]:
    """Load strictly Train-only real snapshots (`s606..s1010`), retiring Player 1 completely!
    Returns a weighted list of ~420 real battle jobs per shard (`>=40%` of 1,000-job shard)
    balanced so combined with 580 `eco_mode=2` ProcGen jobs the net ratio is:
      ~40% Pure-Living PvE / ~35% Pale PvE / ~25% Self-Play Mirror.
    """
    tr_seeds = {"606", "707", "808", "909", "1010"}
    bad_seeds = ("_s101_", "_s202_", "_s303_", "_s404_", "_s505_")

    def _check_clean(k: str) -> None:
        kl = k.lower()
        assert "player1" not in kl and not kl.startswith("p1_"), f"RETIRED PLAYER 1 LEAKED: {k}"
        for bs in bad_seeds:
            assert bs not in k, f"HOLDOUT LEAKAGE BLOCKED: {k}"
        assert "blind" not in kl and "track_d" not in kl, f"EVAL LEAKAGE BLOCKED: {k}"

    # 1. Track A Pale (80) & Track C Early Pale (32) via `_load_track_splits()` — STRICTLY SKIP `b_tr` (Retired Player 1!)
    all_snaps, (a_tr, _b_tr_retired, c_tr), _ = _load_track_splits()
    pale_a_jsons: List[str] = []
    for k in sorted(a_tr):
        _check_clean(k)
        pale_a_jsons.append(json.dumps(all_snaps[k], separators=(",", ":")))

    pale_c_jsons: List[str] = []
    for k in sorted(c_tr):
        _check_clean(k)
        pale_c_jsons.append(json.dumps(all_snaps[k], separators=(",", ":")))

    # 2. Real Train Mirrors (`snapshots_multi_v3.json["snapshots"]` mirror_* s606..s1010)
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

    # 3. NEW Representative Pure-Living Track B (`snapshots_living_track_b_v1.json["snapshots"]` s606..s1010)
    liv_b_path = DATA_DIR / "snapshots_living_track_b_v1.json"
    assert liv_b_path.exists(), f"Missing Phase 1 Living Track B dataset: {liv_b_path}"
    liv_b_raw = json.loads(liv_b_path.read_text(encoding="utf-8"))
    liv_b = liv_b_raw.get("snapshots", liv_b_raw)
    liv_b_jsons: List[str] = []
    for k in sorted(liv_b.keys()):
        if not any(f"_s{s}_" in k or k.endswith(f"_s{s}") for s in tr_seeds):
            continue
        _check_clean(k)
        liv_b_jsons.append(json.dumps(liv_b[k], separators=(",", ":")))

    assert len(pale_a_jsons) >= 60, f"Expected >=60 Track A Pale train snaps, got {len(pale_a_jsons)}"
    assert len(pale_c_jsons) >= 24, f"Expected >=24 Track C Pale train snaps, got {len(pale_c_jsons)}"
    assert len(liv_b_jsons) == 50, f"Expected 50 Living Track B train snaps, got {len(liv_b_jsons)}"
    assert len(mirror_jsons) >= 5, f"Expected >=5 real Train mirrors, got {len(mirror_jsons)}"

    # Tile real snapshots to hit exact shard job budget: 240 Pale + 140 Living + 40 Mirror = 420 Real jobs (42.0% of 1000)
    def _tile(lst: List[str], target: int) -> List[str]:
        out: List[str] = []
        while len(out) < target:
            out.extend(lst)
        return out[:target]

    real_pool = (
        _tile(pale_a_jsons, 176)
        + _tile(pale_c_jsons, 64)
        + _tile(liv_b_jsons, 140)
        + _tile(mirror_jsons, 40)
    )
    meta = {
        "uniq_pale_a": len(pale_a_jsons),
        "uniq_pale_c": len(pale_c_jsons),
        "uniq_liv_b": len(liv_b_jsons),
        "uniq_mirror": len(mirror_jsons),
        "pool_pale": 240,
        "pool_liv": 140,
        "pool_mirror": 40,
        "pool_total": len(real_pool),
    }
    return real_pool, meta


def _summarize_shard_recs(recs: List[Dict[str, object]]) -> str:
    n = max(1, len(recs))
    eco = [0, 0, 0, 0]
    contested = 0
    r16 = 0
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
    p_pale = 100.0 * eco[0] / n
    p_liv = 100.0 * (eco[1] + eco[2]) / n
    p_bst = 100.0 * eco[2] / n
    p_mir = 100.0 * eco[3] / n
    return (
        f"eco[Pale={p_pale:.1f}% LivPvE={p_liv:.1f}%(Beast={p_bst:.1f}%) MirSP={p_mir:.1f}%] "
        f"contested={100.0*contested/n:.1f}% R1-6={100.0*r16/n:.1f}%"
    )


def generate_shards(args) -> Tuple[List[pathlib.Path], pathlib.Path, pathlib.Path]:
    SHARD_DIR.mkdir(parents=True, exist_ok=True)
    real_pool, meta = load_gen80_real_train_pool()
    real_pct = 100.0 * meta["pool_total"] / max(1, meta["pool_total"] + args.procgen_per_shard)
    print(
        f"[DataGen Gen80] Unique Train real snaps: PaleA={meta['uniq_pale_a']} PaleC={meta['uniq_pale_c']} "
        f"LivingTrackB={meta['uniq_liv_b']} Mirror={meta['uniq_mirror']} (Player1=RETIRED!)\n"
        f"  Per-shard jobs: Real={meta['pool_total']} ({real_pct:.1f}% >= 40%) + ProcGen(eco_mode=2)={args.procgen_per_shard}",
        flush=True,
    )

    # 1. STRICTLY UNBIASED `val_crn32.zbin` (`n_screen=0, n_refine=32`, ZERO pre-screening -> ZERO winner's curse!)
    # Uses disjoint ProcGen seeds (`8099001`) + balanced subset of real Train snaps with fresh trajectory seeds!
    val_path = SHARD_DIR / "val_crn32.zbin"
    val_snaps = real_pool[::3]  # 140 balanced real snapshots (80 Pale + 47 Living + 13 Mirror)
    if not val_path.exists() or args.regen:
        t0 = time.perf_counter()
        raw_v, n_kept, n_scan = rs.generate_afterstate_dataset_bytes(
            val_snaps,
            args.val_procgen,
            5,       # 5 nodes/battle (1-2 per round -> R1-R8) across ~420 battles -> ~1,600+ diverse unbiased nodes!
            0,       # STRICT ZERO PRE-SCREENING (`n_screen = 0`)!
            32,      # Full 32-CRN unbiased evaluation on EVERY candidate!
            0.0,
            1.0,
            8099001,
            True,
            0.0,     # Keep full Q_sym range in Val (policy evaluated on contested |Q_0|<=160 + overall)
            2,       # eco_mode=2
        )
        comp = zlib.compress(raw_v, level=3)
        val_path.write_bytes(comp)
        dt = time.perf_counter() - t0
        v_recs = unpack_afterstate_binary(raw_v)
        print(
            f"[Val CRN32 Unbiased] kept={n_kept} (screen=0, refine=32) | zbin={len(comp)/1e6:.1f}MB ({dt:.1f}s) | "
            f"{_summarize_shard_recs(v_recs)}",
            flush=True,
        )
        del v_recs, raw_v

    # 2. Extra Ultra-Low-Noise `val_crn64.zbin` (`n_screen=0, n_refine=64`, ~800+ nodes) for SNR ceiling check!
    val64_path = SHARD_DIR / "val_crn64.zbin"
    if not val64_path.exists() or args.regen:
        t0 = time.perf_counter()
        raw_v64, n_k64, _ = rs.generate_afterstate_dataset_bytes(
            val_snaps,
            150,
            4,
            0,       # STRICT ZERO PRE-SCREENING
            64,      # Full 64-CRN reference!
            0.0,
            1.0,
            8099777,
            True,
            0.0,
            2,
        )
        comp64 = zlib.compress(raw_v64, level=3)
        val64_path.write_bytes(comp64)
        dt = time.perf_counter() - t0
        print(f"[Val CRN64 Ref] kept={n_k64} (screen=0, refine=64) | zbin={len(comp64)/1e6:.1f}MB ({dt:.1f}s)", flush=True)
        del raw_v64

    # 3. Training shards (`n_screen=4` fast gate -> pure independent sample-split `n_refine=28` CRN on contested hard forks!)
    shard_paths: List[pathlib.Path] = []
    tot_kept = 0
    t_all = time.perf_counter()
    for si in range(args.n_shards):
        sp = SHARD_DIR / f"shard_{si:02d}.zbin"
        shard_paths.append(sp)
        if sp.exists() and not args.regen:
            continue
        t0 = time.perf_counter()
        seed_i = 8010001 + si * 104729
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
            2,  # eco_mode=2 (Gen 80 unified 40/35/25 schedule)
        )
        comp = zlib.compress(raw_b, level=2)
        sp.write_bytes(comp)
        dt = time.perf_counter() - t0
        tot_kept += n_kept
        summ = _summarize_shard_recs(unpack_afterstate_binary(raw_b)) if si == 0 or si == args.n_shards - 1 else ""
        print(
            f"  [Shard {si+1:02d}/{args.n_shards:02d}] scan={n_scan:5d} kept={n_kept:5d} "
            f"({n_kept/max(dt,0.1):.1f} kept/s) | zbin={len(comp)/1e6:5.1f}MB | {dt:5.1f}s "
            f"| tot={tot_kept:,} el={time.perf_counter()-t_all:.0f}s {summ}",
            flush=True,
        )
        del raw_b
    return shard_paths, val_path, val64_path


def collate_afterstate_microbatch(
    recs: List[Dict[str, object]], device: torch.device
) -> Dict[str, torch.Tensor]:
    """Pack variable-K, variable-N True Afterstate decision nodes into ONE flat dynamic-N GPU batch."""
    flat_states = []
    post_indices: List[int] = []
    cand_list: List[np.ndarray] = []
    q_list: List[np.ndarray] = []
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
        # Gen 80 Layer-3: Relaxed teacher softmax temperature tau=13.0 (in [12.0, 14.0]) to prevent overfitting MC noise!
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
        "pi_pad": torch.from_numpy(pi_pad).to(device, non_blocking=True),
        "k_mask": torch.from_numpy(k_mask).to(device, non_blocking=True),
        "k_list": k_list,
        "eco": torch.tensor(eco_list, dtype=torch.int64, device=device),
    }


def compute_afterstate_losses_gen80(
    model: HexAfterstateNetGen79,
    batch: Dict[str, torch.Tensor],
    use_bf16: bool = True,
) -> Tuple[torch.Tensor, Dict[str, float]]:
    """Gen 80 Layer-3 Loss aligned with zero-sum `Q_sym` (`[-305, +305]`):
    - Policy supervision (`loss_kl` at tau=13.0 + `loss_pair` at dq>=8.0) ONLY on contested states (`|Q_0| <= 160.0`)
      with `1.5x` weight on decisive `R1-R6` clash rounds (`pre_glob[:, 0] <= 6.5/15.0`)!
    - Value supervision (`loss_val`, `VALUE_SCALE=180.0`) on ALL states (contested + blowouts) + native `0.10*(v_pos+v_neg)^2`
      symmetry penalty + native 1B `tanh(v_pos)` parity anchor (eliminating post-hoc val_head distillation!).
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

    # Contested core (`|Q_0| <= 160.0` -> 1.00x) + clutch/casualty-saving band (`160 < |Q_0| <= 265` w/ spread>=12 -> 0.30x)
    # + R1-R6 decisive clash weight (`1.5x`); true hopeless/won blowouts (`|Q_0| > 265`) receive 0.0 policy gradient!
    q0 = q_pad[:, 0]
    q_masked_hi = torch.where(k_mask, q_pad, torch.full_like(q_pad, -1e9))
    q_masked_lo = torch.where(k_mask, q_pad, torch.full_like(q_pad, 1e9))
    q_spread = q_masked_hi.max(dim=-1).values - q_masked_lo.min(dim=-1).values
    is_contested = q0.abs() <= CONTESTED_Q_MAX
    is_clutch = (~is_contested) & (q0.abs() <= 265.0) & (q_spread >= 12.0)
    tier_w = torch.where(is_contested, 1.0, torch.where(is_clutch, 0.30, 0.0))
    pre_round_norm = batch["glob"][pre_n, 0].float()
    round_w = torch.where(pre_round_norm <= EARLY_ROUND_GLOB_MAX, 1.5, 1.0)
    pol_w = round_w * tier_w

    # 1. Relaxed ListNet KL Divergence (`tau = 13.0`), contested + clutch states, R1-R6 1.5x!
    log_p = F.log_softmax(logits_pad, dim=-1)
    pi_tgt = batch["pi_pad"].float()
    kl_per_node = -(pi_tgt * log_p.clamp(min=-20.0)).sum(dim=-1)
    if pol_w.sum() > 0.5:
        loss_kl = (kl_per_node * pol_w).sum() / pol_w.sum().clamp(min=1e-6)
    else:
        loss_kl = logits_raw.sum() * 0.0

    # 2. High-SNR Margin Pairwise Ranking Loss (`dq >= 8.0`), contested + clutch states, R1-R6 1.5x!
    dq = q_pad.unsqueeze(2) - q_pad.unsqueeze(1)  # [B, K, K]
    dl = logits_pad.unsqueeze(2) - logits_pad.unsqueeze(1)
    pol_active = is_contested | is_clutch
    pair_valid = k_mask.unsqueeze(2) & k_mask.unsqueeze(1) & (dq >= PAIR_MIN_DQ) & pol_active.view(-1, 1, 1)
    if pair_valid.any():
        pw_3d = pol_w.view(-1, 1, 1).expand_as(dq)
        w_pair = pw_3d[pair_valid] * torch.log1p((dq[pair_valid] - 4.0).clamp(min=0.0) / 8.0)
        loss_pair = (w_pair * F.softplus(0.65 - dl[pair_valid])).sum() / w_pair.sum().clamp(min=1e-6)
    else:
        loss_pair = logits_raw.sum() * 0.0

    # 3. Full-Range Zero-Sum Value Regression (`VALUE_SCALE=180.0`) on ALL nodes + Tight Native 1B Parity Anchor!
    q_best_node = q_masked_hi.max(dim=-1).values
    v_tgt_pre = torch.tanh(q_best_node / VALUE_SCALE)
    v_tgt_post = torch.tanh(q_flat / VALUE_SCALE)

    loss_val_2b = (
        0.80 * F.smooth_l1_loss(v_all_f[pre_n], v_tgt_pre, beta=0.12)
        + 0.20 * F.smooth_l1_loss(v_all_f[post_idx], v_tgt_post, beta=0.12)
    )
    loss_val_1b = (
        0.80 * F.smooth_l1_loss(v_1b_f[pre_n], v_tgt_pre, beta=0.12)
        + 0.20 * F.smooth_l1_loss(v_1b_f[post_idx], v_tgt_post, beta=0.12)
    )
    # Direct 1B-to-2B consistency + raw antisym zero-centering drives `1B-vs-2B MAE <= 0.008` natively!
    loss_1b2b = F.smooth_l1_loss(v_1b_f, v_all_f.detach(), beta=0.05)
    loss_val = loss_val_2b + 0.60 * loss_val_1b + 0.50 * loss_1b2b + 0.35 * v_sym_pen

    # 4. Auxiliary Next-Round Casualty & Morale-Collapse Risk BCE
    loss_aux = F.binary_cross_entropy_with_logits(aux_logits_post, aux_tgt)

    loss_tot = 1.00 * loss_kl + 2.20 * loss_pair + 1.25 * loss_val + 0.25 * loss_aux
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
def evaluate_afterstate_records(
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
    top1_gain = 0.0
    oracle_gain = 0.0
    val_mae_2b = 0.0
    val_mae_1b = 0.0
    mae_1b_vs_2b = 0.0
    val_n = 0
    aux_bce_sum = 0.0
    aux_n = 0
    eco_p10_ok = [0.0, 0.0, 0.0, 0.0]
    eco_p10_tot = [0.0, 0.0, 0.0, 0.0]

    for i in range(0, len(recs), microbatch):
        sub = recs[i : i + microbatch]
        batch = collate_afterstate_microbatch(sub, device)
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
            vt = math.tanh(float(np.max(qs)) / VALUE_SCALE)
            val_mae_2b += abs(float(v_pre_2b[bi]) - vt)
            val_mae_1b += abs(float(v_pre_1b[bi]) - vt)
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
        "pair_auc_20": 100.0 * pair20_ok / max(1.0, pair20_tot),
        "pale_auc_10": 100.0 * eco_p10_ok[0] / max(1.0, eco_p10_tot[0]),
        "liv_auc_10": 100.0 * eco_p10_ok[1] / max(1.0, eco_p10_tot[1]),
        "beast_auc_10": 100.0 * eco_p10_ok[2] / max(1.0, eco_p10_tot[2]),
        "mirror_auc_10": 100.0 * eco_p10_ok[3] / max(1.0, eco_p10_tot[3]),
        "top1_gain": top1_gain / n_nd,
        "oracle_gain": oracle_gain / n_nd,
        "val_mae": val_mae_2b / max(1, val_n),
        "val_mae_1b": val_mae_1b / max(1, val_n),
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
    print(f"[Train Gen80] Device={device} ({torch.cuda.get_device_name(0) if device.type=='cuda' else 'CPU'})", flush=True)

    val_recs = unpack_afterstate_binary(zlib.decompress(val_path.read_bytes()))
    val64_recs = unpack_afterstate_binary(zlib.decompress(val64_path.read_bytes())) if val64_path.exists() else None
    print(
        f"[Val] Unbiased CRN32: {len(val_recs):,} nodes ({_summarize_shard_recs(val_recs)})"
        + (f"\n      Unbiased CRN64: {len(val64_recs):,} nodes" if val64_recs else ""),
        flush=True,
    )

    # Gen 80 Slim ~4.15M Single-Track 1B Architecture w/ 16-aligned Fused Shared Hex-Graph Bias (N=64 B=128 = 3.74ms!)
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
    print(f"[Model Gen80] HexAfterstateNetGen79 ({cfg['d_model']}d/{cfg['n_heads']}H/{cfg['n_layers']}L/{cfg['d_ff']}ff) params={n_params:,} ({n_params/1e6:.2f}M)", flush=True)

    if args.resume_ckpt and pathlib.Path(args.resume_ckpt).exists():
        rck = torch.load(args.resume_ckpt, map_location=device, weights_only=False)
        model.load_state_dict(rck["state_dict"])
        print(f"[Resume] Loaded {args.resume_ckpt}", flush=True)

    # Count actual nodes across shards once (fast header read from first shard * n_shards)
    s0_n = len(unpack_afterstate_binary(zlib.decompress(shard_paths[0].read_bytes())))
    steps_per_epoch = max(1, (len(shard_paths) * s0_n) // (args.microbatch * args.grad_accum))
    total_steps = max(100, steps_per_epoch * args.epochs)
    warmup_steps = max(25, int(0.06 * total_steps))
    print(f"[Schedule] shards={len(shard_paths)} est_nodes/shard={s0_n:,} steps/ep~={steps_per_epoch} total_steps~={total_steps}", flush=True)

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=2e-2, betas=(0.9, 0.98))

    def lr_lambda(step: int) -> float:
        if step < warmup_steps:
            return float(step + 1) / float(warmup_steps)
        prog = min(1.0, float(step - warmup_steps) / float(max(1, total_steps - warmup_steps)))
        return 0.04 + 0.96 * 0.5 * (1.0 + math.cos(math.pi * prog))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_lambda)
    ckpt_out = pathlib.Path(args.out_ckpt) if args.out_ckpt else (DATA_DIR / "gen80_afterstate_4m_precal.pt")
    best_score = -1.0
    rng = np.random.default_rng(80001)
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
                    batch = collate_afterstate_microbatch(ch, device)
                    loss, m = compute_afterstate_losses_gen80(model, batch, use_bf16=(device.type == "cuda"))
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
        val_m = evaluate_afterstate_records(model, val_recs, device, microbatch=64)
        val64_m = evaluate_afterstate_records(model, val64_recs, device, microbatch=64) if val64_recs else None
        ep_dt = time.perf_counter() - ep_t0
        cur_lr = opt.param_groups[0]["lr"]
        v64_s = f" | CRN64={val64_m['pair_auc_10']:.2f}%(con={val64_m['pair_auc_10_contested']:.2f}%)" if val64_m else ""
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

        # Composite model selection: balances unbiased CRN32 + low-noise CRN64 + Value MAE & 1B-vs-2B parity!
        v64_s_val = (0.50 * val64_m["pair_auc_10"] + 0.50 * val64_m["pair_auc_10_contested"]) if val64_m else val_m["pair_auc_10"]
        sel_score = (
            0.35 * val_m["pair_auc_10"]
            + 0.30 * val_m["pair_auc_10_contested"]
            + 0.35 * v64_s_val
            - 20.0 * val_m["val_mae"]
            - 30.0 * max(0.0, val_m["mae_1b_vs_2b"] - 0.010)
        )
        if sel_score > best_score:
            best_score = sel_score
            torch.save(
                {
                    "version": 5,
                    "gen": 80,
                    "arch": "HexAfterstateNetGen79",
                    "value_scale": VALUE_SCALE,
                    "softmax_tau": SOFTMAX_TAU,
                    "pair_min_dq": PAIR_MIN_DQ,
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
                f"  -> Saved NEW BEST Gen80 precal ({ckpt_out.name}: CRN32={val_m['pair_auc_10']:.2f}%, "
                f"con={val_m['pair_auc_10_contested']:.2f}%, 1B2B={val_m['mae_1b_vs_2b']:.4f})",
                flush=True,
            )

    # Exact tensor-level antisymmetry check
    ckpt = torch.load(ckpt_out, map_location=device, weights_only=False)
    model.load_state_dict(ckpt["state_dict"])
    model.eval()
    b_chk = collate_afterstate_microbatch(val_recs[:16], device)
    es, ps, gs = swap_perspective_tensors(b_chk["ent"], b_chk["pair"], b_chk["glob"])
    with torch.inference_mode():
        _, vp, _ = model.forward_board(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        _, vn, _ = model.forward_board(es, ps, gs)
        anti_err = float((vp + vn).abs().max().item())
    bm = ckpt["val_metrics"]
    print(
        f"\n=== GEN 80 PRE-CALIBRATION COMPLETE ({(time.perf_counter()-t_train0)/60.0:.1f} min) ===\n"
        f"Params={n_params:,} ({n_params/1e6:.2f}M) | Unbiased CRN32 PairAUC(>=10)={bm['pair_auc_10']:.2f}% "
        f"(Contested={bm['pair_auc_10_contested']:.2f}%) | ValMAE={bm['val_mae']:.4f} | 1B-vs-2B MAE={bm['mae_1b_vs_2b']:.4f} "
        f"| Exact Antisym |V++V-|={anti_err:.2e} | Saved: {ckpt_out}",
        flush=True,
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n-shards", type=int, default=16)
    ap.add_argument("--procgen-per-shard", type=int, default=580)
    ap.add_argument("--val-procgen", type=int, default=260)
    ap.add_argument("--nodes-per-battle", type=int, default=8)
    ap.add_argument("--n-screen", type=int, default=4)
    ap.add_argument("--n-refine", type=int, default=28)
    ap.add_argument("--hard-delta", type=float, default=8.0)
    ap.add_argument("--quiet-keep", type=float, default=0.10)
    ap.add_argument("--d-model", type=int, default=256)
    ap.add_argument("--n-heads", type=int, default=8)
    ap.add_argument("--n-layers", type=int, default=4)
    ap.add_argument("--d-ff", type=int, default=1024)
    ap.add_argument("--head-hidden", type=int, default=256)
    ap.add_argument("--epochs", type=int, default=8)
    ap.add_argument("--microbatch", type=int, default=112)
    ap.add_argument("--grad-accum", type=int, default=2)
    ap.add_argument("--lr", type=float, default=7e-4)
    ap.add_argument("--dropout", type=float, default=0.08)
    ap.add_argument("--regen", action="store_true")
    ap.add_argument("--gen-only", action="store_true")
    ap.add_argument("--resume-ckpt", type=str, default="")
    ap.add_argument("--out-ckpt", type=str, default="")
    args = ap.parse_args()

    shard_paths, val_path, val64_path = generate_shards(args)
    if not args.gen_only:
        train_model(args, shard_paths, val_path, val64_path)


if __name__ == "__main__":
    main()
