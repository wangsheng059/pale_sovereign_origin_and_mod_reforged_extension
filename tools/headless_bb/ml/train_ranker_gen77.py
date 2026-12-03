#!/usr/bin/env python3
"""Gen 77 Phase 4: Million-Node Multi-Ecosystem Self-Play Expert Iteration (Iter 2 -> Iter 3 -> Iter 4+)
on 24-Core Rust (`headless_bb_rs` v2) + RTX 4090 (`HexEntityRankerNet v2`).

Features:
  - 40 Tokens = up to 32 visible actors + up to 4 visible corpses + up to 4 high-ground/chokepoint tiles.
  - 6-way Atomic + 4-way Macro dual-mode Candidate Ranking + Exact Perspective-Antisymmetric Value Head.
  - Sharded `float16`/`int8` disk streaming (< 3 GB RAM for 1.5M-2M nodes!).
  - Strict Data Isolation: Three-Track Train (`s606..s1010`) + Multi-Ecosystem ProcGen ONLY!
    ZERO Holdout (`s101..s505`), ZERO Track D, ZERO Blind77!
"""
from __future__ import annotations

import argparse
import gc
import json
import pathlib
import sys
import time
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
    swap_perspective_tensors,
)


DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
SHARD_DIR = DATA_DIR / "_tmp_g77_shards"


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
) -> Tuple[int, int, float]:
    """Generate one chunk via 24-core Rust `generate_ranking_dataset_bytes` and save compactly as float16/int8."""
    t0 = time.perf_counter()
    ent_b, pair_b, cand_b, glob_b, q_b, meta_b, n = rs.generate_ranking_dataset_bytes(
        train_jsons, n_procgen, nodes_per_battle, n_crn_rollouts, seed, use_puct_policy
    )
    ent = np.frombuffer(ent_b, dtype=np.float32).reshape(n, MAX_NN_ENTITIES, F_ENT).astype(np.float16)
    pair = np.frombuffer(pair_b, dtype=np.int8).reshape(n, MAX_NN_ENTITIES, MAX_NN_ENTITIES, F_PAIR).copy()
    cand = np.frombuffer(cand_b, dtype=np.float32).reshape(n, MAX_NN_CANDS, F_CAND).astype(np.float16)
    glob = np.frombuffer(glob_b, dtype=np.float32).reshape(n, F_GLOBAL).astype(np.float16)
    q_crn = np.frombuffer(q_b, dtype=np.float32).reshape(n, MAX_NN_CANDS).copy()
    meta = np.frombuffer(meta_b, dtype=np.uint8).reshape(n, 2).copy()
    n_macro = int((meta[:, 1] == 1).sum())

    shard_path.mkdir(parents=True, exist_ok=True)
    np.save(shard_path / "ent.npy", ent)
    np.save(shard_path / "pair.npy", pair)
    np.save(shard_path / "cand.npy", cand)
    np.save(shard_path / "glob.npy", glob)
    np.save(shard_path / "q.npy", q_crn)
    np.save(shard_path / "meta.npy", meta)
    dt = time.perf_counter() - t0
    del ent_b, pair_b, cand_b, glob_b, q_b, meta_b, ent, pair, cand, glob, q_crn, meta
    gc.collect()
    return n, n_macro, dt


def load_shard_arrays(shard_path: pathlib.Path):
    return (
        np.load(shard_path / "ent.npy"),
        np.load(shard_path / "pair.npy"),
        np.load(shard_path / "cand.npy"),
        np.load(shard_path / "glob.npy"),
        np.load(shard_path / "q.npy"),
        np.load(shard_path / "meta.npy"),
    )


def compute_ranking_losses_v2(
    logits: torch.Tensor,
    val_pred: torch.Tensor,
    q_crn: torch.Tensor,
    n_valid: torch.Tensor,
    tau: float = 24.0,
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
    pair_valid = valid_mask.unsqueeze(2) & valid_mask.unsqueeze(1) & (dq > 2.5)
    if pair_valid.any():
        w = (dq.clamp(min=0.0, max=160.0) / 30.0) * pair_valid.to(logits.dtype)
        pair_loss = (F.softplus(-dl) * w).sum() / w.sum().clamp(min=1.0)
    else:
        pair_loss = logits.new_tensor(0.0)

    q_mean = (q_crn * valid_mask.to(q_crn.dtype)).sum(dim=-1) / n_valid.clamp(min=1).to(q_crn.dtype)
    v_target = torch.tanh(q_mean / 220.0)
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
    oracle_gain = 0.0
    model_gain = 0.0
    val_mae = 0.0
    use_amp = device.type == "cuda"

    for sp in shard_paths:
        ent_np, pair_np, cand_np, glob_np, q_np, meta_np = load_shard_arrays(sp)
        n = len(q_np)
        for st in range(0, n, batch_size):
            ed = min(n, st + batch_size)
            ent = torch.from_numpy(ent_np[st:ed]).to(device, dtype=torch.float32, non_blocking=True)
            pair = torch.from_numpy(pair_np[st:ed]).to(device, dtype=torch.float32, non_blocking=True) / 80.0
            cand = torch.from_numpy(cand_np[st:ed]).to(device, dtype=torch.float32, non_blocking=True)
            glob = torch.from_numpy(glob_np[st:ed]).to(device, dtype=torch.float32, non_blocking=True)
            q_crn = torch.from_numpy(q_np[st:ed]).to(device, dtype=torch.float32, non_blocking=True)
            n_valid = torch.from_numpy(meta_np[st:ed, 0].astype(np.int64)).to(device, non_blocking=True)
            is_mac = torch.from_numpy(meta_np[st:ed, 1] == 1).to(device, non_blocking=True)

            with torch.inference_mode():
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
            spread = best_q - q_crn.masked_fill(~valid_mask, 1e9).min(dim=-1).values

            tot_n += B
            top1_hits += int((pred_idx == best_idx).sum().item())
            sig_m = spread >= 15.0
            sig_n += int(sig_m.sum().item())
            sig_top1 += int(((pred_idx == best_idx) & sig_m).sum().item())
            oracle_gain += float((best_q - base_q).sum().item())
            model_gain += float((pred_q - base_q).sum().item())
            val_mae += float((val_pred - torch.tanh(mean_q / 220.0)).abs().sum().item())

            dq = q_crn.unsqueeze(2) - q_crn.unsqueeze(1)
            dl = logits.unsqueeze(2) - logits.unsqueeze(1)
            pm = valid_mask.unsqueeze(2) & valid_mask.unsqueeze(1) & (dq >= 10.0)
            pair_t += float(pm.sum().item())
            pair_c += float(((dl > 0) & pm).sum().item())

            pm_m = pm & is_mac.view(B, 1, 1)
            pm_a = pm & (~is_mac).view(B, 1, 1)
            mac_pair_t += float(pm_m.sum().item())
            mac_pair_c += float(((dl > 0) & pm_m).sum().item())
            atm_pair_t += float(pm_a.sum().item())
            atm_pair_c += float(((dl > 0) & pm_a).sum().item())

    return {
        "n": tot_n,
        "top1_acc": top1_hits / max(1, tot_n),
        "sig_n": sig_n,
        "sig_top1_acc": sig_top1 / max(1, sig_n),
        "pair_auc_10": pair_c / max(1.0, pair_t),
        "macro_auc_10": mac_pair_c / max(1.0, mac_pair_t),
        "atomic_auc_10": atm_pair_c / max(1.0, atm_pair_t),
        "model_gain_vs_base": model_gain / max(1, tot_n),
        "oracle_gain_vs_base": oracle_gain / max(1, tot_n),
        "capture_ratio": model_gain / max(1e-6, oracle_gain),
        "val_mae": val_mae / max(1, tot_n),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iter", type=int, default=2, help="Expert Iteration index (2, 3, 4...)")
    ap.add_argument("--n-new-shards", type=int, default=14, help="New shards to generate this iteration")
    ap.add_argument("--n-val-shards", type=int, default=2, help="Disjoint validation shards (created once)")
    ap.add_argument("--procgen-per-shard", type=int, default=2200)
    ap.add_argument("--train-repeats-per-shard", type=int, default=3)
    ap.add_argument("--nodes-per-battle", type=int, default=16)
    ap.add_argument("--crn-rollouts", type=int, default=16)
    ap.add_argument("--use-puct-policy", action="store_true")
    ap.add_argument("--epochs", type=int, default=16)
    ap.add_argument("--batch-size", type=int, default=1024)
    ap.add_argument("--lr", type=float, default=4.0e-4)
    ap.add_argument("--dropout", type=float, default=0.08)
    ap.add_argument("--weight-decay", type=float, default=2e-4)
    ap.add_argument("--d-model", type=int, default=192)
    ap.add_argument("--n-heads", type=int, default=6)
    ap.add_argument("--n-layers", type=int, default=3)
    ap.add_argument("--seed", type=int, default=77200)
    ap.add_argument("--init-ckpt", type=str, default="")
    ap.add_argument("--out-ckpt", type=str, default="")
    ap.add_argument("--value-every", type=int, default=2, help="Compute value loss every N batches for 2x speedup")
    args = ap.parse_args()

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"=== Gen 77 Phase 4 Expert Iteration [Iter {args.iter}] (device={device}) ===", flush=True)
    if device.type == "cuda":
        print(f"    GPU: {torch.cuda.get_device_name(0)} | VRAM={torch.cuda.get_device_properties(0).total_memory/1e9:.1f}GB", flush=True)

    train_jsons = load_strict_train_snapshot_jsons(repeats=args.train_repeats_per_shard)
    print(f"[Isolation] Loaded {len(train_jsons)} strict Three-Track Train copies (0 Holdout, 0 Track D, 0 Blind).", flush=True)

    SHARD_DIR.mkdir(parents=True, exist_ok=True)
    # 1. Create disjoint Validation shards ONCE (fixed across Iter 2 -> Iter 3 -> Iter 4 for apples-to-apples AUC!)
    val_shards: List[pathlib.Path] = []
    for vi in range(args.n_val_shards):
        vp = SHARD_DIR / f"val_{vi:02d}"
        val_shards.append(vp)
        if not (vp / "q.npy").exists():
            # Use disjoint high-precision validation seed range (990_000+) & high CRN=24 for low-noise ground truth!
            n_s, n_m, dt = generate_shard_to_disk(
                vp, train_jsons[: len(train_jsons) // max(1, args.train_repeats_per_shard)],
                1200, args.nodes_per_battle, 24, 990001 + vi * 7919, False
            )
            print(f"[Val Shard {vi:02d}] {n_s:,} nodes (Macro={n_m:,}, Atomic={n_s-n_m:,}) in {dt:.1f}s", flush=True)

    # 2. Generate new training shards for this Expert Iteration
    existing_tr = sorted(p for p in SHARD_DIR.glob("tr_iter*_s*") if (p / "q.npy").exists())
    new_tot = 0
    t_gen0 = time.perf_counter()
    for si in range(args.n_new_shards):
        sp = SHARD_DIR / f"tr_iter{args.iter}_s{si:02d}"
        if not (sp / "q.npy").exists():
            sd = args.seed + args.iter * 100000 + si * 7919
            n_s, n_m, dt = generate_shard_to_disk(
                sp, train_jsons, args.procgen_per_shard, args.nodes_per_battle,
                args.crn_rollouts, sd, args.use_puct_policy
            )
            new_tot += n_s
            print(
                f"  [Gen Iter{args.iter} Shard {si+1:02d}/{args.n_new_shards}] "
                f"{n_s:,} nodes (Macro={n_m:,}, Atomic={n_s-n_m:,}) in {dt:.1f}s ({n_s/max(1e-6,dt):.0f} nodes/s)",
                flush=True,
            )

    all_tr_shards = sorted(p for p in SHARD_DIR.glob("tr_iter*_s*") if (p / "q.npy").exists())
    tot_tr_nodes = sum(int(np.load(p / "q.npy", mmap_mode="r").shape[0]) for p in all_tr_shards)
    tot_va_nodes = sum(int(np.load(p / "q.npy", mmap_mode="r").shape[0]) for p in val_shards)
    print(
        f"[Dataset Ready] Train={tot_tr_nodes:,} nodes across {len(all_tr_shards)} shards "
        f"(+{new_tot:,} new in {time.perf_counter()-t_gen0:.1f}s) | Val={tot_va_nodes:,} nodes",
        flush=True,
    )

    cfg = {
        "version": 2,
        "iter": args.iter,
        "d_model": args.d_model,
        "n_heads": args.n_heads,
        "n_layers": args.n_layers,
        "dropout": args.dropout,
        "infer_temp": 1.0,
        "max_ent": MAX_NN_ENTITIES,
        "f_ent": F_ENT,
        "max_cands": MAX_NN_CANDS,
        "f_cand": F_CAND,
        "f_global": F_GLOBAL,
        "use_v2_head": True,
    }
    model = HexEntityRankerNet(
        d_model=cfg["d_model"],
        n_heads=cfg["n_heads"],
        n_layers=cfg["n_layers"],
        dropout=cfg["dropout"],
        f_ent=F_ENT,
        f_cand=F_CAND,
        f_global=F_GLOBAL,
        use_v2_head=True,
    ).to(device)
    if args.init_ckpt and pathlib.Path(args.init_ckpt).exists():
        prev = torch.load(args.init_ckpt, map_location=device, weights_only=True)
        model.load_state_dict(prev["state_dict"])
        print(f"[Warm-Start] Loaded weights from {args.init_ckpt}", flush=True)

    n_params = sum(p.numel() for p in model.parameters())
    print(f"[Model] HexEntityRankerNet v2.1 (SetAttn+KindEmb+TF32) params = {n_params:,}", flush=True)

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay, betas=(0.9, 0.98))
    exact_steps_per_ep = sum(
        (int(np.load(p / "q.npy", mmap_mode="r").shape[0]) + args.batch_size - 1) // args.batch_size
        for p in all_tr_shards
    )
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
    for ep in range(1, args.epochs + 1):
        model.train()
        loss_sum = 0.0
        nb = 0
        shard_order = list(all_tr_shards)
        rng_np.shuffle(shard_order)
        for sp in shard_order:
            ent_np, pair_np, cand_np, glob_np, q_np, meta_np = load_shard_arrays(sp)
            n = len(q_np)
            perm = rng_np.permutation(n)
            for st in range(0, n, args.batch_size):
                idx = perm[st : st + args.batch_size]
                if len(idx) < 8:
                    continue
                gstep += 1
                do_val = (gstep % max(1, args.value_every) == 0)
                ent = torch.from_numpy(ent_np[idx]).to(device, dtype=torch.float32, non_blocking=True)
                pair = torch.from_numpy(pair_np[idx]).to(device, dtype=torch.float32, non_blocking=True) / 80.0
                cand = torch.from_numpy(cand_np[idx]).to(device, dtype=torch.float32, non_blocking=True)
                glob = torch.from_numpy(glob_np[idx]).to(device, dtype=torch.float32, non_blocking=True)
                q_crn = torch.from_numpy(q_np[idx]).to(device, dtype=torch.float32, non_blocking=True)
                n_valid = torch.from_numpy(meta_np[idx, 0].astype(np.int64)).to(device, non_blocking=True)

                opt.zero_grad(set_to_none=True)
                logits, val_pred = model(ent, pair, cand, glob, compute_value=do_val)
                kl_l, pair_l, val_l = compute_ranking_losses_v2(logits, val_pred, q_crn, n_valid, tau=20.0)
                loss = kl_l + 1.15 * pair_l + (0.45 * val_l if do_val else 0.0)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()
                sched.step()
                loss_sum += float(loss.item())
                nb += 1

        m = evaluate_shards(model, val_shards, device, batch_size=args.batch_size)
        sel = m["pair_auc_10"] + 0.4 * m["capture_ratio"]
        if sel > best_score:
            best_score = sel
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            best_metrics = m
        print(
            f"  Ep {ep:02d}/{args.epochs} | Loss={loss_sum/max(1,nb):.4f} | "
            f"Val PairAUC(>=10)={m['pair_auc_10']*100:5.2f}% (Mac={m['macro_auc_10']*100:5.2f}% Atm={m['atomic_auc_10']*100:5.2f}%) | "
            f"SigTop1={m['sig_top1_acc']*100:5.2f}% | Capture={m['capture_ratio']*100:4.1f}% | ValMAE={m['val_mae']:.3f}",
            flush=True,
        )

    dt_tr = time.perf_counter() - t_tr0
    assert best_state is not None and best_metrics is not None
    model.load_state_dict(best_state)
    model.eval()

    # Exact Perspective Antisymmetry Gate: |V(s) + V(swap(s))| < 1e-5
    ent_v, pair_v, cand_v, glob_v, _, _ = load_shard_arrays(val_shards[0])
    with torch.inference_mode():
        e_sub = torch.from_numpy(ent_v[:128]).to(device, dtype=torch.float32)
        p_sub = torch.from_numpy(pair_v[:128]).to(device, dtype=torch.float32) / 80.0
        c_sub = torch.from_numpy(cand_v[:128]).to(device, dtype=torch.float32)
        g_sub = torch.from_numpy(glob_v[:128]).to(device, dtype=torch.float32)
        _, v1 = model(e_sub, p_sub, c_sub, g_sub, compute_value=True)
        es, ps, gs = swap_perspective_tensors(e_sub, p_sub, g_sub)
        _, v2 = model(es, ps, c_sub, gs, compute_value=True)
        max_asym = float((v1 + v2).abs().max().item())
    print(f"[Symmetry Gate] max |V(s) + V(swap(s))| = {max_asym:.2e} (threshold < 1e-5)", flush=True)
    assert max_asym < 1e-5, f"Perspective antisymmetry violated: {max_asym}"

    out_path = pathlib.Path(args.out_ckpt) if args.out_ckpt else (DATA_DIR / f"gen77_ranker_iter{args.iter}.pt")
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

    # Single-node RTX 4090 inference latency gate check on REAL compact live JSON!
    from tools.headless_bb.engine import HeadlessBattle
    from tools.headless_bb.plan_b_policy import serialize_public_live_json
    inf = Gen76RankerInference(out_path)
    hb_lat = HeadlessBattle(json.loads(train_jsons[0]), rng_seed=101)
    sample_live_json, sample_ruid = serialize_public_live_json(hb_lat, hb_lat.actors[0])
    for _ in range(8):
        inf.predict_from_json(sample_live_json, sample_ruid, mode_macro=False, compute_value=False)
    times_nv = [inf.predict_from_json(sample_live_json, sample_ruid, mode_macro=(i % 2 == 0), compute_value=False)["infer_ms"] for i in range(60)]
    times_v = [inf.predict_from_json(sample_live_json, sample_ruid, mode_macro=(i % 2 == 0), compute_value=True)["infer_ms"] for i in range(60)]
    times_nv.sort()
    times_v.sort()
    print(
        f"[Inference Latency Live {len(sample_live_json)}B] "
        f"val=F P50={times_nv[30]:.2f} ms P99={times_nv[-1]:.2f} ms | "
        f"val=T P50={times_v[30]:.2f} ms P99={times_v[-1]:.2f} ms | "
        f"supports_atomic_v2={inf.supports_atomic_v2}",
        flush=True,
    )
    print(f"=== GEN 77 ITER {args.iter} TRAINING COMPLETE ===", flush=True)


if __name__ == "__main__":
    main()
