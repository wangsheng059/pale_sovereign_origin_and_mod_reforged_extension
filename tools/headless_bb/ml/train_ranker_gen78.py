#!/usr/bin/env python3
"""Gen 78 Phase 3: Million-Node Multi-Ecosystem Expert Iteration (v3 Target Token Gather + 64-Token Balanced Graph)
on 24-Core Rust (`headless_bb_rs` v3) + RTX 4090 (`HexEntityRankerNet v3`, 3.000M params).

Key Upgrades over Gen 77 v2.1:
  - 64 Tokens = 48 balanced actors (with Enemy HVT Caster/Champion preservation) + 8 corpses + 8 terrain anchors.
  - F_CAND = 32 with explicit `target_token_slot` (actor OR corpse) + dest geometry (`dx/dy`, `adj_allies`, `adj_foes`, `free_nbs`).
  - Dynamic Batch-N slicing during training (matches dynamic-N ONNX deployment & 2x faster on RTX 4090!).
  - Fast `zlib(level=1)` compressed pair shards (~6.5 KB/node -> ~10 GB total for 1.5M nodes on D:).
  - Calibrated antisymmetric Value target `tanh(Q / 150.0)` matching Rust `ort` Value Leaf Cutoff exact inverse!
  - Strict Data Isolation: Three-Track Train (`s606..s1010`) + Multi-Ecosystem ProcGen ONLY!
    ZERO Holdout (`s101..s505`), ZERO Track D, ZERO Blind65..78!
"""
from __future__ import annotations

import argparse
import concurrent.futures
import gc
import json
import pathlib
import sys
import time
import zlib
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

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
    export_v3_to_onnx,
    swap_perspective_tensors,
)


DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
SHARD_DIR = DATA_DIR / "_tmp_g78_shards"
VALUE_SCALE = 150.0


def load_strict_train_snapshot_jsons(repeats: int = 2) -> List[str]:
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
    return snaps_out * max(1, repeats)


def generate_shard_to_disk(
    shard_path: pathlib.Path,
    train_jsons: List[str],
    n_procgen: int,
    nodes_per_battle: int,
    n_crn_rollouts: int,
    seed: int,
    use_puct_policy: bool,
) -> Tuple[int, int, float, float]:
    """Generate one chunk via 24-core Rust `generate_ranking_dataset_bytes` and save zlib-compressed pair shard."""
    t0 = time.perf_counter()
    ent_b, pair_b, cand_b, glob_b, q_b, meta_b, n = rs.generate_ranking_dataset_bytes(
        train_jsons, n_procgen, nodes_per_battle, n_crn_rollouts, seed, use_puct_policy
    )
    ent = np.frombuffer(ent_b, dtype=np.float32).reshape(n, MAX_NN_ENTITIES, F_ENT).astype(np.float16)
    cand = np.frombuffer(cand_b, dtype=np.float32).reshape(n, MAX_NN_CANDS, F_CAND).astype(np.float16)
    glob = np.frombuffer(glob_b, dtype=np.float32).reshape(n, F_GLOBAL).astype(np.float16)
    q_crn = np.frombuffer(q_b, dtype=np.float32).reshape(n, MAX_NN_CANDS).copy()
    meta = np.frombuffer(meta_b, dtype=np.uint8).reshape(n, 2).copy()
    n_macro = int((meta[:, 1] == 1).sum())

    # Compress sparse zero-padded [n, 64, 64, 8] int8 pair tensor with fast zlib(level=1) (~7x reduction!)
    pair_z = zlib.compress(pair_b, level=1)

    shard_path.mkdir(parents=True, exist_ok=True)
    np.save(shard_path / "ent.npy", ent)
    (shard_path / "pair.i8.zlib").write_bytes(pair_z)
    np.save(shard_path / "cand.npy", cand)
    np.save(shard_path / "glob.npy", glob)
    np.save(shard_path / "q.npy", q_crn)
    np.save(shard_path / "meta.npy", meta)

    mb = sum(p.stat().st_size for p in shard_path.iterdir() if p.is_file()) / (1024 * 1024)
    dt = time.perf_counter() - t0
    del ent_b, pair_b, pair_z, cand_b, glob_b, q_b, meta_b, ent, cand, glob, q_crn, meta
    gc.collect()
    return n, n_macro, dt, mb


def load_shard_arrays(shard_path: pathlib.Path):
    ent = np.load(shard_path / "ent.npy")
    n = ent.shape[0]
    pz = shard_path / "pair.i8.zlib"
    if pz.exists():
        raw = zlib.decompress(pz.read_bytes())
        pair = np.frombuffer(raw, dtype=np.int8).reshape(n, MAX_NN_ENTITIES, MAX_NN_ENTITIES, F_PAIR)
    else:
        pair = np.load(shard_path / "pair.npy")
    cand = np.load(shard_path / "cand.npy")
    glob = np.load(shard_path / "glob.npy")
    q_crn = np.load(shard_path / "q.npy")
    meta = np.load(shard_path / "meta.npy")
    return ent, pair, cand, glob, q_crn, meta


def slice_batch_dynamic_n(
    ent_np: np.ndarray, pair_np: np.ndarray, idx: np.ndarray
) -> Tuple[np.ndarray, np.ndarray]:
    """Trim trailing all-padding entity slots per batch so model trains natively across dynamic N in [16..64] (2x faster!)."""
    e_b = ent_np[idx]
    active = (e_b[:, :, 1] + e_b[:, :, 2] + e_b[:, :, 36] + e_b[:, :, 37]) > 0.5
    col_any = active.any(axis=0)
    nz = np.nonzero(col_any)[0]
    n_dyn = int(nz[-1]) + 1 if len(nz) > 0 else 16
    n_dyn = max(16, min(MAX_NN_ENTITIES, n_dyn))
    if n_dyn < MAX_NN_ENTITIES:
        return e_b[:, :n_dyn, :], pair_np[idx, :n_dyn, :n_dyn, :]
    return e_b, pair_np[idx]


def compute_ranking_losses_v3(
    logits: torch.Tensor,
    val_pred: torch.Tensor,
    q_crn: torch.Tensor,
    n_valid: torch.Tensor,
    tau: float = 20.0,
) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    B, K = logits.shape
    arange_k = torch.arange(K, device=logits.device).unsqueeze(0)
    valid_mask = arange_k < n_valid.unsqueeze(1)

    masked_q = q_crn.masked_fill(~valid_mask, -1e4)
    q_max = masked_q.max(dim=-1, keepdim=True).values
    target_probs = torch.softmax((masked_q - q_max) / tau, dim=-1)
    target_probs = target_probs * valid_mask.to(target_probs.dtype)
    target_probs = target_probs / target_probs.sum(dim=-1, keepdim=True).clamp(min=1e-6)

    masked_logits = logits.masked_fill(~valid_mask, -1e4)
    log_probs = F.log_softmax(masked_logits, dim=-1)
    kl_loss = -(target_probs * log_probs).sum(dim=-1).mean()

    dq = q_crn.unsqueeze(2) - q_crn.unsqueeze(1)
    dl = logits.unsqueeze(2) - logits.unsqueeze(1)
    pair_valid = valid_mask.unsqueeze(2) & valid_mask.unsqueeze(1) & (dq > 2.0)
    if pair_valid.any():
        w = (dq.clamp(min=0.0, max=160.0) / 28.0) * pair_valid.to(logits.dtype)
        pair_loss = (F.softplus(-dl) * w).sum() / w.sum().clamp(min=1.0)
    else:
        pair_loss = logits.new_tensor(0.0)

    # Antisymmetric Value Target matching Rust `value_to_bb_score` exact inverse (`VALUE_SCALE = 150.0`)
    q_mean = (q_crn * valid_mask.to(q_crn.dtype)).sum(dim=-1) / n_valid.clamp(min=1).to(q_crn.dtype)
    v_target = torch.tanh(q_mean / VALUE_SCALE)
    val_loss = F.smooth_l1_loss(val_pred, v_target)
    return kl_loss, pair_loss, val_loss


@torch.inference_mode()
def evaluate_shards(model: nn.Module, shard_paths: List[pathlib.Path], device: torch.device, batch_size: int = 512) -> Dict[str, float]:
    model.eval()
    tot_n = 0
    top1_hits = 0
    sig_n = 0
    sig_top1 = 0
    pair_c = 0.0
    pair_t = 0.0
    mac_pair_c = 0.0
    mac_pair_t = 0.0
    atm_pair_c = 0.0
    atm_pair_t = 0.0
    atm25_pair_c = 0.0
    atm25_pair_t = 0.0
    oracle_gain = 0.0
    model_gain = 0.0
    val_mae = 0.0
    vp_list: List[np.ndarray] = []
    vt_list: List[np.ndarray] = []

    for sp in shard_paths:
        ent_np, pair_np, cand_np, glob_np, q_np, meta_np = load_shard_arrays(sp)
        n = len(q_np)
        for st in range(0, n, batch_size):
            ed = min(n, st + batch_size)
            idx = np.arange(st, ed)
            e_sub, p_sub = slice_batch_dynamic_n(ent_np, pair_np, idx)
            ent = torch.from_numpy(e_sub).to(device, dtype=torch.float32, non_blocking=True)
            pair = torch.from_numpy(p_sub).to(device, dtype=torch.float32, non_blocking=True) / 80.0
            cand = torch.from_numpy(cand_np[st:ed]).to(device, dtype=torch.float32, non_blocking=True)
            glob = torch.from_numpy(glob_np[st:ed]).to(device, dtype=torch.float32, non_blocking=True)
            q_crn = torch.from_numpy(q_np[st:ed]).to(device, dtype=torch.float32, non_blocking=True)
            n_valid = torch.from_numpy(meta_np[st:ed, 0].astype(np.int64)).to(device, non_blocking=True)
            is_mac = torch.from_numpy(meta_np[st:ed, 1] == 1).to(device, non_blocking=True)

            logits, val_pred = model(ent, pair, cand, glob, compute_value=True)
            logits = logits.float()
            val_pred = val_pred.float()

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
            v_tgt = torch.tanh(mean_q / VALUE_SCALE)
            spread = best_q - q_crn.masked_fill(~valid_mask, 1e9).min(dim=-1).values

            tot_n += B
            top1_hits += int((pred_idx == best_idx).sum().item())
            sig_m = spread >= 15.0
            sig_n += int(sig_m.sum().item())
            sig_top1 += int(((pred_idx == best_idx) & sig_m).sum().item())
            oracle_gain += float((best_q - base_q).sum().item())
            model_gain += float((pred_q - base_q).sum().item())
            val_mae += float((val_pred - v_tgt).abs().sum().item())
            vp_list.append(val_pred.cpu().numpy())
            vt_list.append(v_tgt.cpu().numpy())

            dq = q_crn.unsqueeze(2) - q_crn.unsqueeze(1)
            dl = logits.unsqueeze(2) - logits.unsqueeze(1)
            pm = valid_mask.unsqueeze(2) & valid_mask.unsqueeze(1) & (dq >= 10.0)
            pair_t += float(pm.sum().item())
            pair_c += float(((dl > 0) & pm).sum().item())

            pm_m = pm & is_mac.view(B, 1, 1)
            pm_a = pm & (~is_mac).view(B, 1, 1)
            pm_a25 = valid_mask.unsqueeze(2) & valid_mask.unsqueeze(1) & (dq >= 25.0) & (~is_mac).view(B, 1, 1)
            mac_pair_t += float(pm_m.sum().item())
            mac_pair_c += float(((dl > 0) & pm_m).sum().item())
            atm_pair_t += float(pm_a.sum().item())
            atm_pair_c += float(((dl > 0) & pm_a).sum().item())
            atm25_pair_t += float(pm_a25.sum().item())
            atm25_pair_c += float(((dl > 0) & pm_a25).sum().item())

    vp_all = np.concatenate(vp_list) if vp_list else np.zeros(1)
    vt_all = np.concatenate(vt_list) if vt_list else np.zeros(1)
    val_corr = float(np.corrcoef(vp_all, vt_all)[0, 1]) if len(vp_all) > 2 else 0.0

    return {
        "n": tot_n,
        "top1_acc": top1_hits / max(1, tot_n),
        "sig_n": sig_n,
        "sig_top1_acc": sig_top1 / max(1, sig_n),
        "pair_auc_10": pair_c / max(1.0, pair_t),
        "macro_auc_10": mac_pair_c / max(1.0, mac_pair_t),
        "atomic_auc_10": atm_pair_c / max(1.0, atm_pair_t),
        "atomic_auc_25": atm25_pair_c / max(1.0, atm25_pair_t),
        "model_gain_vs_base": model_gain / max(1, tot_n),
        "oracle_gain_vs_base": oracle_gain / max(1, tot_n),
        "capture_ratio": model_gain / max(1e-6, oracle_gain),
        "val_mae": val_mae / max(1, tot_n),
        "val_corr": val_corr,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iter", type=int, default=1, help="Gen 78 v3 Expert Iteration index (1, 2...)")
    ap.add_argument("--n-new-shards", type=int, default=16, help="New compressed shards to generate this iteration")
    ap.add_argument("--n-val-shards", type=int, default=2, help="Disjoint validation shards (created once)")
    ap.add_argument("--procgen-per-shard", type=int, default=2600)
    ap.add_argument("--train-repeats-per-shard", type=int, default=3)
    ap.add_argument("--nodes-per-battle", type=int, default=16)
    ap.add_argument("--crn-rollouts", type=int, default=16)
    ap.add_argument("--use-puct-policy", action="store_true")
    ap.add_argument("--epochs", type=int, default=14)
    ap.add_argument("--batch-size", type=int, default=768)
    ap.add_argument("--grad-accum", type=int, default=1, help="Gradient accumulation steps (effective batch = batch_size * grad_accum)")
    ap.add_argument("--lr", type=float, default=3.5e-4)
    ap.add_argument("--dropout", type=float, default=0.08)
    ap.add_argument("--weight-decay", type=float, default=2e-4)
    ap.add_argument("--d-model", type=int, default=256)
    ap.add_argument("--n-heads", type=int, default=8)
    ap.add_argument("--n-layers", type=int, default=3)
    ap.add_argument("--seed", type=int, default=78100)
    ap.add_argument("--init-ckpt", type=str, default="")
    ap.add_argument("--out-ckpt", type=str, default="")
    ap.add_argument("--export-onnx", action="store_true")
    ap.add_argument("--onnx-policy-out", type=str, default="")
    ap.add_argument("--onnx-value-out", type=str, default="")
    ap.add_argument("--bf16", action="store_true", help="Use RTX 4090 native BF16 AMP for ~2x faster deep-model training")
    ap.add_argument("--value-every", type=int, default=2, help="Compute antisymmetric value loss every N batches")
    args = ap.parse_args()

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"=== Gen 78 Phase 3 Expert Iteration v3 [Iter {args.iter}] (device={device}) ===", flush=True)
    if device.type == "cuda":
        print(f"    GPU: {torch.cuda.get_device_name(0)} | VRAM={torch.cuda.get_device_properties(0).total_memory/1e9:.1f}GB", flush=True)

    train_jsons = load_strict_train_snapshot_jsons(repeats=args.train_repeats_per_shard)
    print(f"[Isolation] Loaded {len(train_jsons)} strict Three-Track Train copies (0 Holdout, 0 Track D, 0 Blind).", flush=True)

    SHARD_DIR.mkdir(parents=True, exist_ok=True)
    val_shards: List[pathlib.Path] = []
    for vi in range(args.n_val_shards):
        vp = SHARD_DIR / f"val_{vi:02d}"
        val_shards.append(vp)
        if not (vp / "q.npy").exists():
            n_s, n_m, dt, mb = generate_shard_to_disk(
                vp,
                train_jsons[: len(train_jsons) // max(1, args.train_repeats_per_shard)],
                1200,
                args.nodes_per_battle,
                24,
                998001 + vi * 7919,
                False,
            )
            print(f"[Val Shard {vi:02d}] {n_s:,} nodes (Mac={n_m:,}, Atm={n_s-n_m:,}) in {dt:.1f}s ({mb:.1f} MB)", flush=True)

    new_tot = 0
    t_gen0 = time.perf_counter()
    for si in range(args.n_new_shards):
        sp = SHARD_DIR / f"tr_iter{args.iter}_s{si:02d}"
        if not (sp / "q.npy").exists():
            sd = args.seed + args.iter * 100000 + si * 7919
            n_s, n_m, dt, mb = generate_shard_to_disk(
                sp,
                train_jsons,
                args.procgen_per_shard,
                args.nodes_per_battle,
                args.crn_rollouts,
                sd,
                args.use_puct_policy,
            )
            new_tot += n_s
            print(
                f"  [Gen Iter{args.iter} Shard {si+1:02d}/{args.n_new_shards}] "
                f"{n_s:,} nodes (Mac={n_m:,}, Atm={n_s-n_m:,}) in {dt:.1f}s ({n_s/max(1e-6,dt):.0f} nodes/s, {mb:.1f} MB)",
                flush=True,
            )

    all_tr_shards = sorted(p for p in SHARD_DIR.glob("tr_iter*_s*") if (p / "q.npy").exists())
    tot_tr_nodes = sum(int(np.load(p / "q.npy", mmap_mode="r").shape[0]) for p in all_tr_shards)
    tot_va_nodes = sum(int(np.load(p / "q.npy", mmap_mode="r").shape[0]) for p in val_shards)
    tot_gb = sum(f.stat().st_size for p in SHARD_DIR.rglob("*") if p.is_file() for f in [p]) / (1024**3)
    print(
        f"[Dataset Ready] Train={tot_tr_nodes:,} nodes across {len(all_tr_shards)} shards "
        f"(+{new_tot:,} new in {time.perf_counter()-t_gen0:.1f}s) | Val={tot_va_nodes:,} | Disk={tot_gb:.2f} GB",
        flush=True,
    )

    cfg = {
        "version": 3,
        "iter": args.iter,
        "d_model": args.d_model,
        "n_heads": args.n_heads,
        "n_layers": args.n_layers,
        "dropout": args.dropout,
        "infer_temp": 1.0,
        "value_scale": VALUE_SCALE,
        "max_ent": MAX_NN_ENTITIES,
        "f_ent": F_ENT,
        "max_cands": MAX_NN_CANDS,
        "f_cand": F_CAND,
        "f_global": F_GLOBAL,
        "use_v2_head": False,
        "use_v3_head": True,
    }
    model = HexEntityRankerNet(
        d_model=cfg["d_model"],
        n_heads=cfg["n_heads"],
        n_layers=cfg["n_layers"],
        dropout=cfg["dropout"],
        f_ent=F_ENT,
        f_cand=F_CAND,
        f_global=F_GLOBAL,
        use_v3_head=True,
    ).to(device)
    if args.init_ckpt and pathlib.Path(args.init_ckpt).exists():
        prev = torch.load(args.init_ckpt, map_location=device, weights_only=True)
        model.load_state_dict(prev["state_dict"])
        print(f"[Warm-Start] Loaded v3 weights from {args.init_ckpt}", flush=True)

    n_params = sum(p.numel() for p in model.parameters())
    print(f"[Model] HexEntityRankerNet v3 (64-Tok + TargetGather + DynamicN, bf16={args.bf16}) params = {n_params:,} ({n_params/1e6:.3f}M)", flush=True)
    assert n_params <= 25_000_000, f"Params {n_params:,} unexpectedly large!"

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay, betas=(0.9, 0.98))
    grad_accum = max(1, int(args.grad_accum))
    exact_micro_per_ep = sum(
        (int(np.load(p / "q.npy", mmap_mode="r").shape[0]) + args.batch_size - 1) // args.batch_size
        for p in all_tr_shards
    )
    exact_steps_per_ep = max(1, (exact_micro_per_ep + grad_accum - 1) // grad_accum)
    tot_steps = max(10, exact_steps_per_ep * args.epochs)
    sched = torch.optim.lr_scheduler.OneCycleLR(
        opt,
        max_lr=args.lr,
        total_steps=tot_steps + 2,
        pct_start=0.06,
        anneal_strategy="cos",
        div_factor=10.0,
        final_div_factor=25.0,
    )
    best_score = -1e9
    best_state = None
    best_metrics = None

    t_tr0 = time.perf_counter()
    rng_np = np.random.default_rng(args.seed)
    gstep = 0
    accum_cnt = 0
    # Background 1-shard prefetcher overlaps disk read + zlib.decompress with RTX 4090 BF16 compute!
    with concurrent.futures.ThreadPoolExecutor(max_workers=1) as prefetch_ex:
        for ep in range(1, args.epochs + 1):
            model.train()
            loss_sum = 0.0
            nb = 0
            opt.zero_grad(set_to_none=True)
            accum_cnt = 0
            shard_order = list(all_tr_shards)
            rng_np.shuffle(shard_order)
            next_fut = prefetch_ex.submit(load_shard_arrays, shard_order[0]) if shard_order else None
            for si_idx in range(len(shard_order)):
                ent_np, pair_np, cand_np, glob_np, q_np, meta_np = next_fut.result()
                if si_idx + 1 < len(shard_order):
                    next_fut = prefetch_ex.submit(load_shard_arrays, shard_order[si_idx + 1])
                else:
                    next_fut = None
                n = len(q_np)
                perm = rng_np.permutation(n)
                for st in range(0, n, args.batch_size):
                    idx = perm[st : st + args.batch_size]
                    if len(idx) < 8:
                        continue
                    gstep += 1
                    do_val = (gstep % max(1, args.value_every) == 0)
                    e_sub, p_sub = slice_batch_dynamic_n(ent_np, pair_np, idx)
                    ent = torch.from_numpy(e_sub).to(device, dtype=torch.float32, non_blocking=True)
                    pair = torch.from_numpy(p_sub).to(device, dtype=torch.float32, non_blocking=True) / 80.0
                    cand = torch.from_numpy(cand_np[idx]).to(device, dtype=torch.float32, non_blocking=True)
                    glob = torch.from_numpy(glob_np[idx]).to(device, dtype=torch.float32, non_blocking=True)
                    q_crn = torch.from_numpy(q_np[idx]).to(device, dtype=torch.float32, non_blocking=True)
                    n_valid = torch.from_numpy(meta_np[idx, 0].astype(np.int64)).to(device, non_blocking=True)

                    use_bf16 = bool(args.bf16 and device.type == "cuda")
                    with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=use_bf16):
                        logits, val_pred = model(ent, pair, cand, glob, compute_value=do_val)
                        kl_l, pair_l, val_l = compute_ranking_losses_v3(logits.float(), val_pred.float(), q_crn, n_valid, tau=20.0)
                        loss = kl_l + 1.15 * pair_l + (0.60 * val_l if do_val else 0.0)
                    (loss / float(grad_accum)).backward()
                    accum_cnt += 1
                    loss_sum += float(loss.item())
                    nb += 1
                    if accum_cnt >= grad_accum:
                        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                        opt.step()
                        opt.zero_grad(set_to_none=True)
                        sched.step()
                        accum_cnt = 0
                del ent_np, pair_np, cand_np, glob_np, q_np, meta_np
            if accum_cnt > 0:
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()
                opt.zero_grad(set_to_none=True)
                sched.step()
                accum_cnt = 0

            m = evaluate_shards(model, val_shards, device, batch_size=args.batch_size)
            sel = m["pair_auc_10"] + 0.35 * m["atomic_auc_10"] + 0.30 * m["capture_ratio"] + 0.15 * m["val_corr"]
            if sel > best_score:
                best_score = sel
                best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
                best_metrics = m
            print(
                f"  Ep {ep:02d}/{args.epochs} | Loss={loss_sum/max(1,nb):.4f} | "
                f"Val PairAUC(>=10)={m['pair_auc_10']*100:5.2f}% (Mac={m['macro_auc_10']*100:5.2f}% Atm={m['atomic_auc_10']*100:5.2f}% Atm25={m['atomic_auc_25']*100:5.2f}%) | "
                f"SigTop1={m['sig_top1_acc']*100:5.2f}% | Cap={m['capture_ratio']*100:4.1f}% | "
                f"ValMAE={m['val_mae']:.3f} r={m['val_corr']:.3f}",
                flush=True,
            )

    dt_tr = time.perf_counter() - t_tr0
    assert best_state is not None and best_metrics is not None
    model.load_state_dict(best_state)
    model.eval()

    # Exact Perspective Antisymmetry Gate: |V(s) + V(swap(s))| < 1e-5
    ent_v, pair_v, cand_v, glob_v, _, _ = load_shard_arrays(val_shards[0])
    with torch.inference_mode():
        e_sub = torch.from_numpy(ent_v[:128].copy()).to(device, dtype=torch.float32)
        p_sub = torch.from_numpy(pair_v[:128].copy()).to(device, dtype=torch.float32) / 80.0
        c_sub = torch.from_numpy(cand_v[:128].copy()).to(device, dtype=torch.float32)
        g_sub = torch.from_numpy(glob_v[:128].copy()).to(device, dtype=torch.float32)
        _, v1 = model(e_sub, p_sub, c_sub, g_sub, compute_value=True)
        es, ps, gs = swap_perspective_tensors(e_sub, p_sub, g_sub)
        _, v2 = model(es, ps, c_sub, gs, compute_value=True)
        max_asym = float((v1 + v2).abs().max().item())
    print(f"[Symmetry Gate] max |V(s) + V(swap(s))| = {max_asym:.2e} (threshold < 1e-5)", flush=True)
    assert max_asym < 1e-5, f"Perspective antisymmetry violated: {max_asym}"

    out_path = pathlib.Path(args.out_ckpt) if args.out_ckpt else (DATA_DIR / f"gen78_ranker_iter{args.iter}.pt")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    torch.save(
        {
            "state_dict": best_state,
            "cfg": cfg,
            "val_metrics": best_metrics,
            "n_train_nodes": tot_tr_nodes,
            "n_val_nodes": tot_va_nodes,
            "max_antisym_err": max_asym,
        },
        str(out_path),
    )
    print(f"[Saved] {out_path} ({out_path.stat().st_size / 1024:.1f} KB) | Train time = {dt_tr:.1f}s", flush=True)

    if args.export_onnx:
        p_ox = pathlib.Path(args.onnx_policy_out) if args.onnx_policy_out else (DATA_DIR / "gen78_ranker_v3.onnx")
        v_ox = pathlib.Path(args.onnx_value_out) if args.onnx_value_out else (DATA_DIR / "gen78_value_v3.onnx")
        ox_info = export_v3_to_onnx(model, p_ox, v_ox)
        print(f"[ONNX Exported] {ox_info}", flush=True)

    print(f"=== GEN 78 V3 ITER {args.iter} TRAINING COMPLETE ===", flush=True)


if __name__ == "__main__":
    main()
