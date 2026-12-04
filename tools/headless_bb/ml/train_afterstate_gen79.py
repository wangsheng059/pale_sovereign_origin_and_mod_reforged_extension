#!/usr/bin/env python3
"""Gen 79 Phase 3: Strong-Teacher True Afterstate Self-Play + ~8.01M Single-Track RTX 4090 BF16 Training.

Pipeline:
  1. Generate strictly Train-only (Three-Track Train 146 maps `s606..s1010` + Balanced Multi-Ecosystem Rust ProcGen)
     True Afterstate shards (`_tmp_g79_shards/shard_XX.zbin`) + fixed CRN=32 validation shard (`val_crn32.zbin`).
     ZERO Holdout (`s101..s505`), ZERO Track D, ZERO Blind!
     - 2-stage adaptive strong teacher: Stage A (`n_screen=4`) screens all `K<=12` candidates; hard forks
       (`|ΔQ| >= 8.0`) promote to Stage B (`+n_refine=12` -> 16 CRN rollouts WITH Phase 2 Enemy HVT Min-node
       adversarial counter-lookahead!) + empirical next-round `(core_dead, morale_collapse)` auxiliary risk labels!
  2. Train `HexAfterstateNetGen79` (`d_model=320, n_heads=8, n_layers=6, d_ff=1280`, ~8.01M params) on RTX 4090:
     - BF16 AMP + background thread shard prefetcher + dynamic-N microbatch packing (VRAM strictly < 14.5 GB!).
     - Joint Loss: ListNet KL (`π_MCTS`) + Margin Pairwise Ranking (`Q_MCTS`) + Exact Antisymmetric Value MSE
       (`tanh(Q/150)`) + Auxiliary Next-Round Risk BCE.
  3. Saves best pre-calibration checkpoint (`gen79_afterstate_8m_precal.pt`) and verifies Val Atomic PairAUC(>=10)
     and exact `0.00e+00` antisymmetry.
"""
from __future__ import annotations

import argparse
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
SHARD_DIR = DATA_DIR / "_tmp_g79_shards"
VALUE_SCALE = 150.0


def load_strict_train_snapshot_jsons() -> List[str]:
    """Load ONLY strictly Train-only snapshots (`s606..s1010` — ZERO Holdout, ZERO Track D, ZERO Blind!)."""
    all_snaps, (a_tr, b_tr, c_tr), _ = _load_track_splits()
    tr_keys = list(a_tr) + list(b_tr) + list(c_tr)
    # Also include strictly Train-seed mirror maps (`s606..s1010`) from `snapshots_multi_v3.json` (never s101..s505!)
    tr_seeds = {"606", "707", "808", "909", "1010"}
    m_keys = [
        k for k in sorted(all_snaps.keys())
        if k.startswith("mirror_") and any(f"_s{s}_" in k for s in tr_seeds)
    ]
    all_keys = tr_keys + m_keys
    # Assert zero Holdout seed contamination
    for k in all_keys:
        for bad_s in ("_s101_", "_s202_", "_s303_", "_s404_", "_s505_"):
            assert bad_s not in k, f"DATA LEAKAGE BLOCKED: {k}"
    return [json.dumps(all_snaps[k], separators=(",", ":")) for k in all_keys]


def generate_shards(args) -> Tuple[List[pathlib.Path], pathlib.Path]:
    SHARD_DIR.mkdir(parents=True, exist_ok=True)
    train_jsons = load_strict_train_snapshot_jsons()
    print(f"[DataGen] Loaded {len(train_jsons)} strictly Train-only snapshots (s606..s1010, 0 Holdout/TrackD/Blind)", flush=True)

    val_path = SHARD_DIR / "val_crn32.zbin"
    if not val_path.exists() or args.regen:
        t0 = time.perf_counter()
        raw_v, n_kept, n_scan = rs.generate_afterstate_dataset_bytes(
            train_jsons,
            args.val_procgen,
            14,
            8,   # Stage A screen=8
            24,  # Stage B refine=+24 => 32-CRN ultra-low-variance Val!
            8.0,
            0.15,
            7999001,
            True,
        )
        comp = zlib.compress(raw_v, level=3)
        val_path.write_bytes(comp)
        dt = time.perf_counter() - t0
        print(
            f"[Val Shard] CRN=32 | scanned={n_scan} kept={n_kept} | raw={len(raw_v)/1e6:.1f}MB "
            f"zbin={len(comp)/1e6:.1f}MB ({dt:.1f}s)",
            flush=True,
        )

    shard_paths: List[pathlib.Path] = []
    tot_kept = 0
    tot_scan = 0
    t_all = time.perf_counter()
    for si in range(args.n_shards):
        sp = SHARD_DIR / f"shard_{si:02d}.zbin"
        shard_paths.append(sp)
        if sp.exists() and not args.regen:
            continue
        t0 = time.perf_counter()
        seed_i = 7910001 + si * 97331
        raw_b, n_kept, n_scan = rs.generate_afterstate_dataset_bytes(
            train_jsons,
            args.procgen_per_shard,
            args.nodes_per_battle,
            args.n_screen,
            args.n_refine,
            args.hard_delta,
            args.quiet_keep,
            seed_i,
            True,
        )
        comp = zlib.compress(raw_b, level=2)
        sp.write_bytes(comp)
        dt = time.perf_counter() - t0
        tot_kept += n_kept
        tot_scan += n_scan
        print(
            f"  [Shard {si+1:02d}/{args.n_shards:02d}] scanned={n_scan:5d} kept={n_kept:5d} "
            f"({n_kept/max(dt,0.1):.0f} kept/s) | zbin={len(comp)/1e6:5.1f}MB | {dt:4.1f}s "
            f"| tot_kept={tot_kept:,} elapsed={time.perf_counter()-t_all:.0f}s",
            flush=True,
        )

    # Step 3.3 incremental high-purity Pure-Living (p_style=3 HeavyFront!) + Beasts contested shards!
    if args.n_extra_liv_shards > 0:
        t_ext = time.perf_counter()
        ext_kept = 0
        for ei in range(args.n_extra_liv_shards):
            sp = SHARD_DIR / f"shard_liv_{ei:02d}.zbin"
            shard_paths.append(sp)
            if sp.exists() and not args.regen:
                continue
            t0 = time.perf_counter()
            seed_i = 7990001 + ei * 101113
            # Strictly ProcGen-only Pure-Living/HeavyFront/Beasts contested shards (`-180 <= Q_0 <= 180`, R1-R6 upweighted!)
            raw_b, n_kept, n_scan = rs.generate_afterstate_dataset_bytes(
                [],
                args.extra_procgen_per_shard,
                args.nodes_per_battle,
                args.n_screen,
                max(args.n_refine, 14),
                args.hard_delta,
                args.quiet_keep,
                seed_i,
                True,
                180.0,
                1,
            )
            comp = zlib.compress(raw_b, level=2)
            sp.write_bytes(comp)
            dt = time.perf_counter() - t0
            ext_kept += n_kept
            print(
                f"  [ExtraLivShard {ei+1:02d}/{args.n_extra_liv_shards:02d}] scanned={n_scan:5d} kept={n_kept:5d} "
                f"({n_kept/max(dt,0.1):.0f} kept/s) | zbin={len(comp)/1e6:5.1f}MB | {dt:4.1f}s "
                f"| ext_kept={ext_kept:,} elapsed={time.perf_counter()-t_ext:.0f}s",
                flush=True,
            )

    # Also build a clean contested multi-ecosystem CRN=32 validation shard (`p_style=3` restored, `|Q_0|<=180`) if requested
    val_bal_path = SHARD_DIR / "val_crn32_bal.zbin"
    if args.n_extra_liv_shards > 0 and (not val_bal_path.exists() or args.regen):
        t0 = time.perf_counter()
        raw_vb, nv_k, nv_s = rs.generate_afterstate_dataset_bytes(
            train_jsons[:40], 480, 10, 6, 26, 6.0, 0.10, 7988001, True, 180.0, 0
        )
        val_bal_path.write_bytes(zlib.compress(raw_vb, level=2))
        print(
            f"[ValBal CRN32] Generated {nv_k:,}/{nv_s:,} contested balanced nodes in {time.perf_counter()-t0:.1f}s -> {val_bal_path.name}",
            flush=True,
        )
    return shard_paths, val_path


def collate_afterstate_microbatch(
    recs: List[Dict[str, object]], device: torch.device
) -> Dict[str, torch.Tensor]:
    """Pack variable-K, variable-N True Afterstate decision nodes into ONE flat dynamic-N GPU batch!"""
    flat_states = []
    pre_indices: List[int] = []
    post_indices: List[int] = []
    cand_list: List[np.ndarray] = []
    q_list: List[np.ndarray] = []
    pi_list: List[np.ndarray] = []
    aux_list: List[np.ndarray] = []
    k_list: List[int] = []
    eco_list: List[int] = []

    for r in recs:
        k = int(r["k"])
        st_list = r["states"]
        pre_idx = len(flat_states)
        flat_states.extend(st_list)
        pre_indices.extend([pre_idx] * k)
        post_indices.extend(range(pre_idx + 1, pre_idx + 1 + k))
        cand_list.append(r["cand"])
        q_list.append(r["q"])
        pi_list.append(r["pi"])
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
    # Unpack 64-bit LoS bitmask to [B_st, n_max, n_max] on GPU cleanly via int64 shift
    los_i64 = torch.from_numpy(los_np.view(np.int64)).to(device, non_blocking=True)
    bit_idx = torch.arange(n_max, dtype=torch.int64, device=device).view(1, 1, n_max)
    los_bits = ((los_i64.unsqueeze(-1) >> bit_idx) & 1).to(torch.float32)
    vm_t = torch.from_numpy(vm_np).to(device, non_blocking=True)
    pair_t = reconstruct_pair_from_compact(geom_t, los_bits, vm_t)
    glob_t = torch.from_numpy(glob_np).to(device, dtype=torch.float32, non_blocking=True)

    # Pad per-node candidate targets & flat state index maps to [B_nodes, K_max] for DeepSets Cross-Candidate Scoring!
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
        post_node_idx[ni_idx, ki:] = off + 1  # Safe valid gather index for masked slots
        off += 1 + ki
        q_pad[ni_idx, :ki] = q_list[ni_idx]
        # Sharper strong-teacher softmax (tau=8.0) directly from Q_MCTS!
        qv = q_list[ni_idx]
        ex = np.exp(np.clip((qv - float(np.max(qv))) / 8.0, -20.0, 0.0))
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


def compute_afterstate_losses(
    model: HexAfterstateNetGen79,
    batch: Dict[str, torch.Tensor],
    use_bf16: bool = True,
) -> Tuple[torch.Tensor, Dict[str, float]]:
    with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=use_bf16):
        h_all, v_anti_all, v_pos_raw, v_neg_raw, aux_prob_all, aux_logits_all = model.forward_board_train(
            batch["ent"], batch["pair"], batch["glob"]
        )
        v_1b_all = torch.tanh(v_pos_raw)
        pre_n = batch["pre_node_idx"]     # [B_nd]
        post_n = batch["post_node_idx"]   # [B_nd, K_max]
        k_mask = batch["k_mask"]
        # Feed 1B `tanh(v_pos_raw)` to G79I head for exact 1:1 parity with Rust single-pass 1B ONNX policy inference!
        logits_raw = model.score_candidates_set(
            h_all[pre_n].unsqueeze(1),
            h_all[post_n],
            batch["cand_pad"],
            v_1b_all[pre_n].unsqueeze(1),
            v_1b_all[post_n],
            aux_prob_all[post_n],
            k_mask,
        )

    # Compute losses in FP32 for exact numerical stability!
    logits_pad = logits_raw.float().masked_fill(~k_mask, -1e4)
    v_all_f = v_anti_all.float()
    v_sym_pen = ((v_pos_raw.float() + v_neg_raw.float()) ** 2).mean()
    post_idx = batch["post_idx"]
    aux_logits_post = aux_logits_all[post_idx].float()
    aux_tgt = batch["aux_flat"].float().clamp(0.0, 1.0)
    q_flat = batch["q_flat"].float()

    # 1. Sharpened ListNet KL Divergence vs strong-teacher π_MCTS (tau=8.0)
    log_p = F.log_softmax(logits_pad, dim=-1)
    pi_tgt = batch["pi_pad"].float()
    loss_kl = -(pi_tgt * log_p.clamp(min=-20.0)).sum(dim=-1).mean()

    # 2. High-Weight Margin Pairwise Ranking Loss (directly optimizes Atomic PairAUC(>=10)!)
    q_pad = batch["q_pad"].float()
    dq = q_pad.unsqueeze(2) - q_pad.unsqueeze(1)  # [B, K, K]
    dl = logits_pad.unsqueeze(2) - logits_pad.unsqueeze(1)
    pair_valid = k_mask.unsqueeze(2) & k_mask.unsqueeze(1) & (dq >= 4.0)
    if pair_valid.any():
        w_pair = torch.log1p(dq[pair_valid] / 6.0)
        loss_pair = (w_pair * F.softplus(0.65 - dl[pair_valid])).sum() / w_pair.sum().clamp(min=1e-6)
    else:
        loss_pair = logits_raw.sum() * 0.0

    # 3. Clean Exact Antisymmetric Value MSE + strong zero-centering symmetry anchor `(v_pos + v_neg)^2`!
    q_masked = torch.where(k_mask, q_pad, torch.full_like(q_pad, -1e9))
    q_best_node = q_masked.max(dim=-1).values
    loss_val_pre = F.smooth_l1_loss(v_all_f[pre_n], torch.tanh(q_best_node / VALUE_SCALE), beta=0.15)
    loss_val_post = F.smooth_l1_loss(v_all_f[post_idx], torch.tanh(q_flat / VALUE_SCALE), beta=0.15)
    loss_val = 0.85 * loss_val_pre + 0.15 * loss_val_post + 0.25 * v_sym_pen

    # 4. Auxiliary Next-Round Casualty & Morale-Collapse Risk BCE
    loss_aux = F.binary_cross_entropy_with_logits(aux_logits_post, aux_tgt)

    loss_tot = 1.00 * loss_kl + 2.40 * loss_pair + 1.15 * loss_val + 0.25 * loss_aux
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
    pair20_ok = 0.0
    pair20_tot = 0.0
    top1_gain = 0.0
    oracle_gain = 0.0
    val_mae = 0.0
    val_n = 0
    aux_bce_sum = 0.0
    aux_n = 0
    eco_p10_ok = [0.0, 0.0, 0.0]
    eco_p10_tot = [0.0, 0.0, 0.0]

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
        v_pre_np = v_all[pre_n].float().cpu().numpy()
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
            val_mae += abs(float(v_pre_np[bi]) - math.tanh(float(np.max(qs)) / VALUE_SCALE))
            val_n += 1
            best_m = int(np.argmax(sc))
            best_o = int(np.argmax(qs))
            top1_gain += float(qs[best_m] - qs[0])
            oracle_gain += float(qs[best_o] - qs[0])
            for a in range(k):
                for b_i in range(k):
                    dq = float(qs[a] - qs[b_i])
                    if dq >= 10.0:
                        pair10_tot += 1.0
                        ok = 1.0 if sc[a] > sc[b_i] else (0.5 if sc[a] == sc[b_i] else 0.0)
                        pair10_ok += ok
                        if 0 <= eco < 3:
                            eco_p10_tot[eco] += 1.0
                            eco_p10_ok[eco] += ok
                    if dq >= 20.0:
                        pair20_tot += 1.0
                        pair20_ok += 1.0 if sc[a] > sc[b_i] else (0.5 if sc[a] == sc[b_i] else 0.0)

    n_nd = max(1, len(recs))
    return {
        "n_nodes": len(recs),
        "pair_auc_10": 100.0 * pair10_ok / max(1.0, pair10_tot),
        "pair_auc_20": 100.0 * pair20_ok / max(1.0, pair20_tot),
        "pale_auc_10": 100.0 * eco_p10_ok[0] / max(1.0, eco_p10_tot[0]),
        "liv_auc_10": 100.0 * eco_p10_ok[1] / max(1.0, eco_p10_tot[1]),
        "beast_auc_10": 100.0 * eco_p10_ok[2] / max(1.0, eco_p10_tot[2]),
        "top1_gain": top1_gain / n_nd,
        "oracle_gain": oracle_gain / n_nd,
        "val_mae": val_mae / max(1, val_n),
        "aux_bce": aux_bce_sum / max(1, aux_n),
    }


def _shard_prefetch_worker(shard_paths: List[pathlib.Path], out_q: queue.Queue, stop_ev: threading.Event):
    import concurrent.futures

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


def train_model(args, shard_paths: List[pathlib.Path], val_path: pathlib.Path):
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"[Train] Device={device} ({torch.cuda.get_device_name(0) if device.type=='cuda' else 'CPU'})", flush=True)

    val_recs = unpack_afterstate_binary(zlib.decompress(val_path.read_bytes()))
    val_bal_path = SHARD_DIR / "val_crn32_bal.zbin"
    val_bal_recs = unpack_afterstate_binary(zlib.decompress(val_bal_path.read_bytes())) if val_bal_path.exists() else None
    print(
        f"[Val] Loaded {len(val_recs):,} CRN=32 validation nodes"
        + (f" + {len(val_bal_recs):,} contested balanced CRN=32 nodes" if val_bal_recs else ""),
        flush=True,
    )

    model = HexAfterstateNetGen79(
        d_model=320,
        n_heads=8,
        n_layers=6,
        d_ff=1280,
        head_hidden=256,
        dropout=args.dropout,
    ).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    best_auc10 = -1.0
    if args.resume_ckpt and pathlib.Path(args.resume_ckpt).exists():
        rck = torch.load(args.resume_ckpt, map_location=device, weights_only=False)
        model.load_state_dict(rck["state_dict"])
        best_auc10 = -1.0  # Allow saving improved balanced continue-trained checkpoint cleanly!
        print(
            f"[Resume] Loaded {args.resume_ckpt} (prev CRN32 PairAUC>=10 = {float(rck.get('val_metrics', {}).get('pair_auc_10', -1.0)):.2f}%)",
            flush=True,
        )
    print(f"[Model] HexAfterstateNetGen79 params={n_params:,} ({n_params/1e6:.2f}M)", flush=True)

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=2e-2, betas=(0.9, 0.98))
    # Exact total optimizer step count (~15,000 kept nodes/shard -> accurate cosine schedule across all epochs!)
    est_nodes_per_shard = 15000
    steps_per_epoch = max(1, (len(shard_paths) * est_nodes_per_shard) // (args.microbatch * args.grad_accum))
    total_steps = max(100, steps_per_epoch * args.epochs)
    warmup_steps = max(20, int(0.05 * total_steps))

    def lr_lambda(step: int) -> float:
        if step < warmup_steps:
            return float(step + 1) / float(warmup_steps)
        prog = min(1.0, float(step - warmup_steps) / float(max(1, total_steps - warmup_steps)))
        return 0.04 + 0.96 * 0.5 * (1.0 + math.cos(math.pi * prog))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_lambda)
    ckpt_out = pathlib.Path(args.out_ckpt) if args.out_ckpt else (DATA_DIR / "gen79_afterstate_8m_precal.pt")
    global_step = 0
    rng = np.random.default_rng(79001)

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
        loss_acc = {"tot": 0.0, "kl": 0.0, "pair": 0.0, "val": 0.0, "aux": 0.0}
        loss_cnt = 0
        opt.zero_grad(set_to_none=True)
        accum_i = 0
        peak_vram_gb = 0.0

        while True:
            item = pq.get()
            if item is None:
                break
            _sname, recs = item
            # For legacy shards when contested filtering is active, trim 75% of doomed blowout garbage (`|Q_0| > 190`)
            # while retaining 25% tail samples so `ValMAE` remains calibrated across the full Q-range!
            if args.filter_old_blowout and not _sname.startswith("shard_liv_"):
                recs = [
                    r for r in recs
                    if abs(float(r["q"][0])) <= 190.0 or rng.random() < 0.25
                ]
            perm = rng.permutation(len(recs))
            for start in range(0, len(recs), args.microbatch):
                idxs = perm[start : start + args.microbatch]
                if len(idxs) < 8:
                    continue
                sub = [recs[int(j)] for j in idxs]
                # Guard VRAM strictly < 14.5 GB: cap states per microbatch at <= 768 (uses ~7-9 GB on RTX 4090!)
                tot_st = sum(1 + int(r["k"]) for r in sub)
                if tot_st > 768:
                    chunks = [sub[: len(sub) // 2], sub[len(sub) // 2 :]]
                else:
                    chunks = [sub]
                for ch in chunks:
                    batch = collate_afterstate_microbatch(ch, device)
                    loss, m = compute_afterstate_losses(model, batch, use_bf16=(device.type == "cuda"))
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
                        global_step += 1
            if device.type == "cuda":
                peak_vram_gb = max(peak_vram_gb, torch.cuda.max_memory_allocated() / 1e9)
            del recs
            gc.collect()

        if accum_i > 0:
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            sched.step()
            opt.zero_grad(set_to_none=True)
            global_step += 1

        th.join(timeout=5.0)
        val_m = evaluate_afterstate_records(model, val_recs, device, microbatch=48)
        val_bm = evaluate_afterstate_records(model, val_bal_recs, device, microbatch=48) if val_bal_recs else None
        ep_dt = time.perf_counter() - ep_t0
        cur_lr = opt.param_groups[0]["lr"]
        bal_str = (
            f" | VAL_BAL={val_bm['pair_auc_10']:.2f}% (P={val_bm['pale_auc_10']:.1f}% L={val_bm['liv_auc_10']:.1f}% B={val_bm['beast_auc_10']:.1f}% MAE={val_bm['val_mae']:.4f})"
            if val_bm
            else ""
        )
        print(
            f"[Epoch {ep:02d}/{args.epochs:02d} {ep_dt:5.1f}s | nodes={ep_nodes:,} states={ep_states:,} VRAM={peak_vram_gb:.2f}GB lr={cur_lr:.2e}] "
            f"loss={loss_acc['tot']/max(1,loss_cnt):.3f}(kl={loss_acc['kl']/max(1,loss_cnt):.3f} pair={loss_acc['pair']/max(1,loss_cnt):.3f} "
            f"val={loss_acc['val']/max(1,loss_cnt):.3f} aux={loss_acc['aux']/max(1,loss_cnt):.3f}) | "
            f"VAL PairAUC(>=10)={val_m['pair_auc_10']:.2f}% (Pale={val_m['pale_auc_10']:.1f}% Liv={val_m['liv_auc_10']:.1f}% Beast={val_m['beast_auc_10']:.1f}%) "
            f"PairAUC(>=20)={val_m['pair_auc_20']:.2f}% Top1={val_m['top1_gain']:+.2f}/{val_m['oracle_gain']:+.2f} ValMAE={val_m['val_mae']:.4f} AuxBCE={val_m['aux_bce']:.3f}{bal_str}",
            flush=True,
        )

        sel_score = (0.50 * val_m["pair_auc_10"] + 0.50 * val_bm["pair_auc_10"]) if val_bm else val_m["pair_auc_10"]
        if sel_score > best_auc10:
            best_auc10 = sel_score
            torch.save(
                {
                    "version": 4,
                    "arch": "HexAfterstateNetGen79",
                    "cfg": {
                        "d_model": 320,
                        "n_heads": 8,
                        "n_layers": 6,
                        "d_ff": 1280,
                        "head_hidden": 256,
                        "f_ent": F_ENT,
                        "f_cand": F_CAND,
                        "f_global": F_GLOBAL,
                    },
                    "state_dict": {k: v.detach().cpu() for k, v in model.state_dict().items()},
                    "val_metrics": val_m,
                    "epoch": ep,
                    "n_params": n_params,
                },
                ckpt_out,
            )
            print(f"  -> Saved NEW BEST precal checkpoint ({ckpt_out.name}, Val PairAUC>=10 = {best_auc10:.2f}%)", flush=True)

    # Verify exact 0.00e+00 antisymmetry on saved best model
    ckpt = torch.load(ckpt_out, map_location=device, weights_only=False)
    model.load_state_dict(ckpt["state_dict"])
    model.eval()
    b_chk = collate_afterstate_microbatch(val_recs[:16], device)
    es, ps, gs = swap_perspective_tensors(b_chk["ent"], b_chk["pair"], b_chk["glob"])
    with torch.inference_mode():
        _, vp, _ = model.forward_board(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        _, vn, _ = model.forward_board(es, ps, gs)
        anti_err = float((vp + vn).abs().max().item())
    print(
        f"\n=== PHASE 3 PRE-CALIBRATION COMPLETE ({(time.perf_counter()-t_train0)/60.0:.1f} min) ===\n"
        f"Best Val Atomic PairAUC(>=10) = {best_auc10:.2f}% | Exact Antisym |V+ + V-| = {anti_err:.2e} | Saved: {ckpt_out}",
        flush=True,
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n-shards", type=int, default=24)
    ap.add_argument("--procgen-per-shard", type=int, default=900)
    ap.add_argument("--val-procgen", type=int, default=450)
    ap.add_argument("--nodes-per-battle", type=int, default=16)
    ap.add_argument("--n-screen", type=int, default=4)
    ap.add_argument("--n-refine", type=int, default=12)
    ap.add_argument("--hard-delta", type=float, default=8.0)
    ap.add_argument("--quiet-keep", type=float, default=0.12)
    ap.add_argument("--epochs", type=int, default=5)
    ap.add_argument("--microbatch", type=int, default=96)
    ap.add_argument("--grad-accum", type=int, default=3)
    ap.add_argument("--lr", type=float, default=6e-4)
    ap.add_argument("--dropout", type=float, default=0.08)
    ap.add_argument("--regen", action="store_true")
    ap.add_argument("--gen-only", action="store_true")
    ap.add_argument("--resume-ckpt", type=str, default="")
    ap.add_argument("--out-ckpt", type=str, default="")
    ap.add_argument("--n-extra-liv-shards", type=int, default=0)
    ap.add_argument("--extra-procgen-per-shard", type=int, default=1000)
    ap.add_argument("--filter-old-blowout", action="store_true")
    args = ap.parse_args()

    shard_paths, val_path = generate_shards(args)
    if not args.gen_only:
        train_model(args, shard_paths, val_path)


if __name__ == "__main__":
    main()
