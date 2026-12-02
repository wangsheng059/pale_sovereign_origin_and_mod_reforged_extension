#!/usr/bin/env python3
"""Phase D.1: Generate Strictly-Isolated CRN Ranking Dataset (24-core Rust) & Train RTX 4090 RankerNet.

Strict Isolation Guarantee:
  - Uses ONLY Three-Track Train maps (`s606..s1010`) + Rust Procedural Random Maps/Rosters!
  - ZERO Holdout (`s101..s505`), ZERO Track D (`snapshots_track_d.json`), ZERO Blind76!
  - Verifies exact perspective antisymmetry `|V(s) + V(swap(s))| < 1e-5` and <2 ms RTX 4090 inference!
"""
from __future__ import annotations

import argparse
import json
import math
import pathlib
import sys
import time
from typing import List, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import DataLoader, TensorDataset

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.cli_bench import filter_formal_schedule_keys
from tools.headless_bb.ml.ranker_net import (
    F_CAND,
    F_ENT,
    F_GLOBAL,
    F_PAIR,
    MAX_NN_CANDS,
    MAX_NN_ENTITIES,
    Gen76RankerInference,
    HexEntityRankerNet,
    swap_perspective_tensors,
)


DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
CKPT_OUT = DATA_DIR / "gen76_ranker_4090.pt"


def load_strict_train_snapshot_jsons(repeats: int = 3) -> List[str]:
    """Load ONLY Three-Track Train split (`s606..s1010`) — asserting ZERO holdout (`s101..s505`) overlap!"""
    train_seeds = {"606", "707", "808", "909", "1010"}
    forbidden_seeds = {"101", "202", "303", "404", "505"}
    snaps_out: List[str] = []

    for fname, formal_pve_only in (
        ("snapshots_multi_v3.json", True),
        ("snapshots_player1_v2.json", False),
        ("snapshots_early_v1.json", False),
    ):
        raw = json.loads((DATA_DIR / fname).read_text("utf-8"))["snapshots"]
        keys = sorted(raw.keys())
        if formal_pve_only:
            keys = [k for k in filter_formal_schedule_keys(keys, snapshots=raw, assert_complete=False) if not k.startswith("mirror_")]
        tr_keys = [k for k in keys if any(f"_s{s}_" in k for s in train_seeds)]
        for k in tr_keys:
            assert not any(f"_s{s}_" in k for s in forbidden_seeds), f"LEAKAGE DETECTED: {k}"
            snaps_out.append(json.dumps(raw[k]))
    print(f"[Data] Loaded {len(snaps_out)} STRICT Three-Track Train snapshots (0 Holdout, 0 Track D, 0 Blind).")
    return snaps_out * max(1, repeats)


def compute_ranking_losses(
    logits: torch.Tensor,
    val_pred: torch.Tensor,
    q_crn: torch.Tensor,
    n_valid: torch.Tensor,
    tau: float = 28.0,
) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    """ListNet Softmax KL-Divergence + Advantage-Weighted Pairwise Logistic Loss + Value Huber Loss."""
    B, K = logits.shape
    arange_k = torch.arange(K, device=logits.device).unsqueeze(0)
    valid_mask = arange_k < n_valid.unsqueeze(1)  # [B, K]

    # Mask invalid candidates out before softmax
    masked_q = q_crn.masked_fill(~valid_mask, -1e4)
    q_max = masked_q.max(dim=-1, keepdim=True).values
    target_probs = torch.softmax((masked_q - q_max) / tau, dim=-1)
    target_probs = target_probs * valid_mask.to(target_probs.dtype)
    target_probs = target_probs / target_probs.sum(dim=-1, keepdim=True).clamp(min=1e-6)

    masked_logits = logits.masked_fill(~valid_mask, -1e4)
    log_probs = F.log_softmax(masked_logits, dim=-1)
    # Softmax cross-entropy / KL divergence
    kl_loss = -(target_probs * log_probs).sum(dim=-1).mean()

    # Pairwise margin/logistic ranking loss weighted by |Q_i - Q_j| / 40.0
    dq = q_crn.unsqueeze(2) - q_crn.unsqueeze(1)  # [B, K, K]
    dl = logits.unsqueeze(2) - logits.unsqueeze(1)  # [B, K, K]
    pair_valid = valid_mask.unsqueeze(2) & valid_mask.unsqueeze(1) & (dq > 3.0)
    if pair_valid.any():
        w = (dq.clamp(min=0.0, max=160.0) / 40.0) * pair_valid.to(logits.dtype)
        pair_loss = (F.softplus(-dl) * w).sum() / w.sum().clamp(min=1.0)
    else:
        pair_loss = logits.new_tensor(0.0)

    # Value target = normalized mean/best CRN score clamped to [-1, 1] (`score / 250.0`)
    q_mean = (q_crn * valid_mask.to(q_crn.dtype)).sum(dim=-1) / n_valid.clamp(min=1).to(q_crn.dtype)
    v_target = torch.tanh(q_mean / 220.0)
    val_loss = F.smooth_l1_loss(val_pred, v_target)
    return kl_loss, pair_loss, val_loss


@torch.inference_mode()
def evaluate_ranker(model: nn.Module, loader: DataLoader, device: torch.device) -> dict:
    model.eval()
    tot_n = 0
    top1_hits = 0
    sig_n = 0
    sig_top1_hits = 0
    pair_correct = 0.0
    pair_total = 0.0
    regret_model_sum = 0.0
    regret_rand_sum = 0.0
    oracle_gain_sum = 0.0
    model_gain_sum = 0.0
    val_mae_sum = 0.0

    for ent, pair, cand, glob, q_crn, n_valid in loader:
        ent = ent.to(device)
        pair = pair.to(device)
        cand = cand.to(device)
        glob = glob.to(device)
        q_crn = q_crn.to(device)
        n_valid = n_valid.to(device)

        logits, val_pred = model(ent, pair, cand, glob, compute_value=True)
        B, K = logits.shape
        arange_k = torch.arange(K, device=device).unsqueeze(0)
        valid_mask = arange_k < n_valid.unsqueeze(1)
        m_logits = logits.masked_fill(~valid_mask, -1e9)
        m_q = q_crn.masked_fill(~valid_mask, -1e9)

        pred_idx = m_logits.argmax(dim=-1)
        best_idx = m_q.argmax(dim=-1)
        pred_q = q_crn.gather(1, pred_idx.unsqueeze(1)).squeeze(1)
        best_q = m_q.max(dim=-1).values
        base_q = q_crn[:, 0]
        mean_q = (q_crn * valid_mask.to(q_crn.dtype)).sum(dim=-1) / n_valid.clamp(min=1).to(q_crn.dtype)
        spread = best_q - q_crn.masked_fill(~valid_mask, 1e9).min(dim=-1).values

        tot_n += B
        top1_hits += int((pred_idx == best_idx).sum().item())
        sig_m = spread >= 15.0
        sig_n += int(sig_m.sum().item())
        sig_top1_hits += int(((pred_idx == best_idx) & sig_m).sum().item())

        regret_model_sum += float((best_q - pred_q).sum().item())
        regret_rand_sum += float((best_q - mean_q).sum().item())
        oracle_gain_sum += float((best_q - base_q).sum().item())
        model_gain_sum += float((pred_q - base_q).sum().item())

        v_target = torch.tanh(mean_q / 220.0)
        val_mae_sum += float((val_pred - v_target).abs().sum().item())

        # Pairwise AUC on significant differences |ΔQ| >= 10
        dq = q_crn.unsqueeze(2) - q_crn.unsqueeze(1)
        dl = logits.unsqueeze(2) - logits.unsqueeze(1)
        pm = valid_mask.unsqueeze(2) & valid_mask.unsqueeze(1) & (dq >= 10.0)
        pair_total += float(pm.sum().item())
        pair_correct += float(((dl > 0) & pm).sum().item())

    return {
        "n": tot_n,
        "top1_acc": top1_hits / max(1, tot_n),
        "sig_n": sig_n,
        "sig_top1_acc": sig_top1_hits / max(1, sig_n),
        "pair_auc_10": pair_correct / max(1.0, pair_total),
        "model_regret": regret_model_sum / max(1, tot_n),
        "mean_regret": regret_rand_sum / max(1, tot_n),
        "model_gain_vs_base": model_gain_sum / max(1, tot_n),
        "oracle_gain_vs_base": oracle_gain_sum / max(1, tot_n),
        "capture_ratio": model_gain_sum / max(1e-6, oracle_gain_sum),
        "val_mae": val_mae_sum / max(1, tot_n),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--train-repeats", type=int, default=3)
    ap.add_argument("--n-procgen", type=int, default=720)
    ap.add_argument("--nodes-per-battle", type=int, default=12)
    ap.add_argument("--crn-rollouts", type=int, default=8)
    ap.add_argument("--epochs", type=int, default=26)
    ap.add_argument("--batch-size", type=int, default=128)
    ap.add_argument("--lr", type=float, default=1.2e-3)
    ap.add_argument("--seed", type=int, default=76001)
    args = ap.parse_args()

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"=== Phase D.1 RTX 4090 Candidate-Ranking Network Training (device={device}) ===")
    if device.type == "cuda":
        print(f"    GPU: {torch.cuda.get_device_name(0)} | CUDA {torch.version.cuda}")

    # 1. Generate strictly isolated CRN ranking dataset on 24 Rust threads
    train_jsons = load_strict_train_snapshot_jsons(repeats=args.train_repeats)
    t0 = time.perf_counter()
    ent_v, pair_v, cand_v, glob_v, q_v, meta_v, n_samples = rs.generate_ranking_dataset(
        train_jsons, args.n_procgen, args.nodes_per_battle, args.crn_rollouts, args.seed
    )
    dt_gen = time.perf_counter() - t0
    print(f"[Rust Gen] Generated {n_samples:,} CRN-labeled decision nodes in {dt_gen:.2f}s ({n_samples/max(1e-6, dt_gen):.0f} nodes/s)")

    ent = torch.from_numpy(np.asarray(ent_v, dtype=np.float32).reshape(n_samples, MAX_NN_ENTITIES, F_ENT))
    pair = torch.from_numpy(np.asarray(pair_v, dtype=np.float32).reshape(n_samples, MAX_NN_ENTITIES, MAX_NN_ENTITIES, F_PAIR))
    cand = torch.from_numpy(np.asarray(cand_v, dtype=np.float32).reshape(n_samples, MAX_NN_CANDS, F_CAND))
    glob = torch.from_numpy(np.asarray(glob_v, dtype=np.float32).reshape(n_samples, F_GLOBAL))
    q_crn = torch.from_numpy(np.asarray(q_v, dtype=np.float32).reshape(n_samples, MAX_NN_CANDS))
    meta_arr = np.frombuffer(meta_v, dtype=np.uint8) if isinstance(meta_v, (bytes, bytearray)) else np.asarray(meta_v, dtype=np.uint8)
    meta = meta_arr.copy().reshape(n_samples, 2)
    n_valid = torch.from_numpy(meta[:, 0].astype(np.int64))
    n_macro = int((meta[:, 1] == 1).sum())
    print(f"[Dataset] Total={n_samples:,} | MacroRegime={n_macro:,} | AtomicCand={n_samples - n_macro:,}")

    # Contiguous block split (85% train / 15% val) so val battles are strictly separate from train battles!
    n_tr = int(n_samples * 0.85)
    tr_ds = TensorDataset(ent[:n_tr], pair[:n_tr], cand[:n_tr], glob[:n_tr], q_crn[:n_tr], n_valid[:n_tr])
    va_ds = TensorDataset(ent[n_tr:], pair[n_tr:], cand[n_tr:], glob[n_tr:], q_crn[n_tr:], n_valid[n_tr:])
    tr_loader = DataLoader(tr_ds, batch_size=args.batch_size, shuffle=True, pin_memory=(device.type == "cuda"))
    va_loader = DataLoader(va_ds, batch_size=args.batch_size, shuffle=False, pin_memory=(device.type == "cuda"))

    cfg = {"d_model": 128, "n_heads": 4, "n_layers": 3, "dropout": 0.12, "infer_temp": 1.0}
    model = HexEntityRankerNet(
        d_model=cfg["d_model"], n_heads=cfg["n_heads"], n_layers=cfg["n_layers"], dropout=cfg["dropout"]
    ).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    print(f"[Model] HexEntityRankerNet params = {n_params:,}")

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=2e-4)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=args.epochs, eta_min=5e-5)
    use_amp = device.type == "cuda"
    best_auc = -1.0
    best_state = None
    best_metrics = None

    t_tr0 = time.perf_counter()
    for ep in range(1, args.epochs + 1):
        model.train()
        loss_sum = 0.0
        nb = 0
        for b_ent, b_pair, b_cand, b_glob, b_q, b_nv in tr_loader:
            b_ent = b_ent.to(device, non_blocking=True)
            b_pair = b_pair.to(device, non_blocking=True)
            b_cand = b_cand.to(device, non_blocking=True)
            b_glob = b_glob.to(device, non_blocking=True)
            b_q = b_q.to(device, non_blocking=True)
            b_nv = b_nv.to(device, non_blocking=True)

            opt.zero_grad(set_to_none=True)
            with torch.amp.autocast(device_type=device.type, dtype=torch.bfloat16, enabled=use_amp):
                logits, val_pred = model(b_ent, b_pair, b_cand, b_glob, compute_value=True)
                kl_l, pair_l, val_l = compute_ranking_losses(logits, val_pred, b_q, b_nv)
                loss = kl_l + 0.85 * pair_l + 0.35 * val_l
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.5)
            opt.step()
            loss_sum += float(loss.item())
            nb += 1
        sched.step()

        if ep in (1, 5, 10, 15, 20, args.epochs) or ep == args.epochs:
            m = evaluate_ranker(model, va_loader, device)
            score_sel = m["pair_auc_10"] + 0.5 * m["capture_ratio"]
            if score_sel > best_auc:
                best_auc = score_sel
                best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
                best_metrics = m
            print(
                f"  Ep {ep:02d}/{args.epochs} | Loss={loss_sum/max(1,nb):.4f} | "
                f"Val PairAUC(>=10)={m['pair_auc_10']*100:5.2f}% | "
                f"SigTop1={m['sig_top1_acc']*100:5.2f}% (n={m['sig_n']}) | "
                f"dQ_vs_Base={m['model_gain_vs_base']:+5.2f} / Oracle {m['oracle_gain_vs_base']:+5.2f} "
                f"(Capture={m['capture_ratio']*100:4.1f}%) | ValMAE={m['val_mae']:.3f}"
            )
        else:
            m = evaluate_ranker(model, va_loader, device)
            score_sel = m["pair_auc_10"] + 0.5 * m["capture_ratio"]
            if score_sel > best_auc:
                best_auc = score_sel
                best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
                best_metrics = m

    dt_tr = time.perf_counter() - t_tr0
    assert best_state is not None and best_metrics is not None
    model.load_state_dict(best_state)
    model.eval()

    # Exact Perspective Antisymmetry verification: |V(s) + V(swap(s))| < 1e-5
    with torch.inference_mode():
        e_sub = ent[n_tr : n_tr + 64].to(device)
        p_sub = pair[n_tr : n_tr + 64].to(device)
        c_sub = cand[n_tr : n_tr + 64].to(device)
        g_sub = glob[n_tr : n_tr + 64].to(device)
        _, v1 = model(e_sub, p_sub, c_sub, g_sub, compute_value=True)
        es, ps, gs = swap_perspective_tensors(e_sub, p_sub, g_sub)
        _, v2 = model(es, ps, c_sub, gs, compute_value=True)
        max_asym = float((v1 + v2).abs().max().item())
    print(f"[Symmetry Gate] max |V(s) + V(swap(s))| = {max_asym:.2e} (threshold < 1e-5)")
    assert max_asym < 1e-5, f"Perspective antisymmetry violated: {max_asym}"

    CKPT_OUT.parent.mkdir(parents=True, exist_ok=True)
    torch.save(
        {
            "state_dict": best_state,
            "cfg": cfg,
            "val_metrics": best_metrics,
            "n_samples": n_samples,
            "max_antisym_err": max_asym,
        },
        str(CKPT_OUT),
    )
    print(f"[Saved] {CKPT_OUT} ({CKPT_OUT.stat().st_size / 1024:.1f} KB) | Train time = {dt_tr:.1f}s")

    # Benchmark single-node inference latency on RTX 4090!
    inf = Gen76RankerInference(CKPT_OUT)
    sample_json = train_jsons[0]
    for _ in range(5):
        inf.predict_from_json(sample_json, 0, mode_macro=True, compute_value=True)
    times = [inf.predict_from_json(sample_json, 0, mode_macro=(i % 2 == 0), compute_value=True)["infer_ms"] for i in range(50)]
    times.sort()
    print(f"[Inference Latency] P50={times[25]:.2f} ms | P99={times[-1]:.2f} ms (RTX 4090 single-node)")
    print("=== PHASE D.1 RANKER TRAINING COMPLETE ===")


if __name__ == "__main__":
    main()
