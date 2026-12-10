#!/usr/bin/env python3
"""Gen 86 Stage 3 Trainer, ONNX Exporter & Isolated-Process TRT FP16 Hard-Gate Verifier (`train_gen86.py`).

Strict Single-GPU-Process Isolation (specify EXACTLY ONE mode flag per invocation):
  - `--train-only`: Pure PyTorch CUDA BF16 training of `10.0M` `HexAfterstateNetGen84(F_ENT=54, aux_dim=6)`
    on true-armor `.zbin v5` shards (+ 20% previous-round clean replay), evaluated against 100% pure 32R
    unbiased `val_crn64_gen86.zbin`, then exported to ONNX + `G79I` DeepSets head `.bin`.
  - `--dump-pt-ref`: Pure PyTorch CUDA pass dumping FP32 reference outputs on 32 `val_crn64_gen86.zbin` boards.
  - `--verify-onnx-only`: Pure Rust ORT TRT FP16 pass verifying:
      * RTX 4090 TRT FP16 `N=64, B=64 P50 <= 4.5 ms` & `B=128 P50 <= 8.8 ms`
      * 5-eco GPU antisymmetry `max_v_anti == 0.00e+00`, 3-way `|P_win(swap) - P_loss| < 1e-4`
  - `--verify-parity-only`: Pure Python ORT TRT FP16 pass verifying PyTorch FP32 vs TRT FP16 `max_val_err <= 0.004`.
"""
from __future__ import annotations

import argparse
import gc
import json
import math
import os
import pathlib
import queue
import sys
import threading
import time
import zlib
from typing import Dict, List

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def train_and_export_g86(args) -> None:
    """Pure PyTorch CUDA BF16 training & ONNX/G79I export (`ZERO` ORT/TRT initialization)."""
    import torch
    import torch.nn.functional as F
    from tools.headless_bb.ml.ranker_net import (
        F_CAND,
        F_ENT,
        F_GLOBAL,
        build_gen84_afterstate_10m,
        export_afterstate_gen79_to_onnx,
        swap_perspective_tensors,
        unpack_afterstate_binary,
    )
    from tools.headless_bb.ml.train_gen84 import (
        SOFTMAX_TAU,
        VALUE_SCALE,
        _bucketed_indices,
        _collate_microbatch_v5,
        _compute_losses_gen84,
        _evaluate_val_v5,
        _sha256_file,
        _summarize_shard_v5,
        _warm_start_from_ckpt,
    )

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(
        f"[Train Gen86 Pure-PyTorch] Device={device} "
        f"({torch.cuda.get_device_name(0) if device.type == 'cuda' else 'CPU'})",
        flush=True,
    )

    sdir = pathlib.Path(args.shard_dir)
    shard_paths = sorted(sdir.glob("shard_*.zbin"))
    if args.max_shards > 0:
        shard_paths = shard_paths[: args.max_shards]
    if args.replay_dir and args.replay_shards > 0:
        rpaths = sorted(pathlib.Path(args.replay_dir).glob("shard_*.zbin"))[: args.replay_shards]
        shard_paths = shard_paths + rpaths
        print(f"[Replay G86] Mixed {len(rpaths)} replay shards from {args.replay_dir} -> total {len(shard_paths)} shards", flush=True)
    assert shard_paths, f"No shards found in {sdir}"

    val64_path = pathlib.Path(args.val_zbin)
    assert val64_path.exists(), f"Missing unbiased Gen 86 validation set: {val64_path}"
    val64_recs = unpack_afterstate_binary(zlib.decompress(val64_path.read_bytes()))
    print(f"[Val CRN64_G86] {len(val64_recs):,} nodes | {_summarize_shard_v5(val64_recs)}", flush=True)

    cfg = {
        "d_model": 320,
        "n_heads": 8,
        "n_layers": 6,
        "d_ff": 1280,
        "head_hidden": 256,
        "f_ent": F_ENT,
        "f_cand": F_CAND,
        "f_global": F_GLOBAL,
        "aux_dim": 6,
        "shared_pair_bias": True,
    }
    model = build_gen84_afterstate_10m(dropout=args.dropout).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    print(
        f"[Model Gen86] Dual-Head Antisymmetric 320d/8H/6L/1280ff F_ENT={F_ENT} aux=6 | "
        f"params={n_params:,} ({n_params/1e6:.2f}M)",
        flush=True,
    )

    if args.init_ckpt and pathlib.Path(args.init_ckpt).exists():
        ws_msg = _warm_start_from_ckpt(model, pathlib.Path(args.init_ckpt), device)
        print(f"[WarmStart] From {args.init_ckpt}: {ws_msg}", flush=True)

    init_m = _evaluate_val_v5(model, val64_recs, device, microbatch=48)
    print(
        f"[Init Eval] CRN64={init_m['pair_auc_10']:.2f}%(con={init_m['pair_auc_10_contested']:.2f}% snr={init_m['pair_auc_snr']:.2f}%) "
        f"ValMAE={init_m['val_mae']:.4f} 1B2B={init_m['mae_1b_vs_2b']:.4f} P3MAE={init_m['p3_mae']:.4f} Sym3_1B={init_m['sym3_1b_mae']:.4f}",
        flush=True,
    )

    s0_n = len(unpack_afterstate_binary(zlib.decompress(shard_paths[0].read_bytes())))
    est_ep_nodes = len(shard_paths) * s0_n
    steps_per_ep = max(1, est_ep_nodes // (args.microbatch * args.grad_accum))
    total_steps = max(100, steps_per_ep * args.epochs)
    warmup_steps = max(25, int(0.06 * total_steps))

    fast_params = []
    base_params = []
    for nm, p in model.named_parameters():
        if nm.startswith(("ent_in.", "aux_head.", "delta_")):
            fast_params.append(p)
        else:
            base_params.append(p)
    opt = torch.optim.AdamW(
        [
            {"params": base_params, "lr": args.lr * args.backbone_lr_mult},
            {"params": fast_params, "lr": args.lr},
        ],
        weight_decay=2e-2,
        betas=(0.9, 0.98),
    )

    def lr_lambda(step: int) -> float:
        if step < warmup_steps:
            return float(step + 1) / float(warmup_steps)
        prog = min(1.0, float(step - warmup_steps) / float(max(1, total_steps - warmup_steps)))
        return 0.04 + 0.96 * 0.5 * (1.0 + math.cos(math.pi * prog))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_lambda)

    ckpt_out = pathlib.Path(args.out_ckpt)
    onnx_out = pathlib.Path(args.out_onnx)
    head_out = pathlib.Path(args.out_head)
    ckpt_out.parent.mkdir(parents=True, exist_ok=True)
    onnx_out.parent.mkdir(parents=True, exist_ok=True)
    head_out.parent.mkdir(parents=True, exist_ok=True)

    best_score = -1e9
    rng = np.random.default_rng(args.seed)
    t_train0 = time.perf_counter()

    for ep in range(1, args.epochs + 1):
        ep_t0 = time.perf_counter()
        model.train()
        order = list(shard_paths)
        rng.shuffle(order)

        pq: "queue.Queue[object]" = queue.Queue(maxsize=2)

        def _prefetch(paths: List[pathlib.Path]) -> None:
            for sp in paths:
                recs = unpack_afterstate_binary(zlib.decompress(sp.read_bytes()))
                pq.put((sp.name, recs))
            pq.put(None)

        th = threading.Thread(target=_prefetch, args=(order,), daemon=True)
        th.start()

        loss_acc = {"tot": 0.0, "kl": 0.0, "pair": 0.0, "val": 0.0, "aux": 0.0}
        loss_cnt = 0
        ep_nodes = 0
        ep_states = 0
        accum_i = 0
        peak_vram_gb = 0.0
        ep_zb = float(args.z_blend) * (0.5 + 0.5 * (ep / max(1, args.epochs)))

        opt.zero_grad(set_to_none=True)
        if device.type == "cuda":
            torch.cuda.reset_peak_memory_stats()

        def _train_on_records(recs: List[Dict[str, object]], cur_zb: float) -> None:
            nonlocal accum_i, ep_nodes, ep_states, loss_cnt, peak_vram_gb
            for idxs in _bucketed_indices(recs, args.microbatch, rng):
                sub = [recs[j] for j in idxs]
                n_sub = len(sub)
                chunks: List[List[Dict[str, object]]] = []
                cur_ch: List[Dict[str, object]] = []
                cur_st = 0
                for r in sub:
                    st_r = 1 + int(r["k"])
                    if cur_ch and cur_st + st_r > 720:
                        chunks.append(cur_ch)
                        cur_ch = [r]
                        cur_st = st_r
                    else:
                        cur_ch.append(r)
                        cur_st += st_r
                if cur_ch:
                    chunks.append(cur_ch)

                for ch in chunks:
                    batch = _collate_microbatch_v5(ch, device)
                    loss, m = _compute_losses_gen84(
                        model,
                        batch,
                        use_bf16=(device.type == "cuda"),
                        val_weight=args.val_weight,
                        aux_weight=args.aux_weight,
                        sym_mult=args.sym_mult,
                        z_blend=cur_zb,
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

        while True:
            item = pq.get()
            if item is None:
                break
            _sname, recs = item
            _train_on_records(recs, ep_zb)
            del recs
            gc.collect()
        th.join(timeout=5.0)

        if accum_i > 0:
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            sched.step()
            opt.zero_grad(set_to_none=True)

        v64 = _evaluate_val_v5(model, val64_recs, device, microbatch=48)
        ep_dt = time.perf_counter() - ep_t0
        cur_lr = opt.param_groups[1]["lr"]
        print(
            f"[G86 Ep {ep:02d}/{args.epochs:02d} {ep_dt:5.1f}s zb={ep_zb:.2f} | nd={ep_nodes:,} st={ep_states:,} VRAM={peak_vram_gb:.2f}GB lr={cur_lr:.2e}] "
            f"L={loss_acc['tot']/max(1,loss_cnt):.3f}(kl={loss_acc['kl']/max(1,loss_cnt):.3f} pr={loss_acc['pair']/max(1,loss_cnt):.3f} "
            f"v={loss_acc['val']/max(1,loss_cnt):.3f} ax={loss_acc['aux']/max(1,loss_cnt):.3f}) | "
            f"CRN64={v64['pair_auc_10']:.2f}%(con={v64['pair_auc_10_contested']:.2f}% snr={v64['pair_auc_snr']:.2f}% "
            f"P={v64['pale_auc_10']:.1f}% L={v64['liv_auc_10']:.1f}% B={v64['beast_auc_10']:.1f}% M={v64['mirror_auc_10']:.1f}%) "
            f"Top1={v64['top1_gain']:+.2f}/{v64['oracle_gain']:+.2f} "
            f"ValMAE={v64['val_mae']:.4f} 1B2B={v64['mae_1b_vs_2b']:.4f} P3={v64['p3_mae']:.4f} Sym3={v64['sym3_1b_mae']:.4f}",
            flush=True,
        )

        eco_vals = [x for x in (v64["pale_auc_10"], v64["liv_auc_10"], v64["beast_auc_10"], v64["mirror_auc_10"]) if x > 1.0]
        eco_min = min(eco_vals) if eco_vals else v64["pair_auc_10"]
        sel = (
            0.55 * (0.5 * v64["pair_auc_10"] + 0.5 * v64["pair_auc_10_contested"])
            + 0.25 * eco_min
            + 0.10 * v64["top1_gain"]
            - 60.0 * v64["val_mae"]
            - 45.0 * v64["p3_mae"]
            - 120.0 * max(0.0, v64["mae_1b_vs_2b"] - 0.0045)
        )
        if sel > best_score:
            best_score = sel
            torch.save(
                {
                    "version": 10,
                    "gen": 86,
                    "arch": "HexAfterstateNetGen79_DualHead_10M",
                    "value_scale": VALUE_SCALE,
                    "softmax_tau": SOFTMAX_TAU,
                    "cfg": cfg,
                    "state_dict": {k: v.detach().cpu() for k, v in model.state_dict().items()},
                    "val64_metrics": v64,
                    "epoch": ep,
                    "n_params": n_params,
                },
                ckpt_out,
            )
            print(
                f"  -> Saved NEW BEST Gen86 ({ckpt_out.name}: CRN64={v64['pair_auc_10']:.2f}%, "
                f"ValMAE={v64['val_mae']:.4f}, 1B2B={v64['mae_1b_vs_2b']:.4f})",
                flush=True,
            )

    # Frozen-backbone 1B-vs-2B symmetry polish if needed
    ckpt = torch.load(ckpt_out, map_location=device, weights_only=False)
    model.load_state_dict(ckpt["state_dict"])
    if float(ckpt["val64_metrics"]["mae_1b_vs_2b"]) > 0.0045 or float(ckpt["val64_metrics"]["sym3_1b_mae"]) > 0.004:
        print("[1B-DualHead Polish] Running frozen-backbone val_head + aux_head 1B symmetry refinement...", flush=True)
        for nm, p in model.named_parameters():
            p.requires_grad = nm.startswith(("val_head.", "aux_head."))
        opt_vh = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad], lr=1.5e-4, weight_decay=1e-3)
        model.eval()
        for sp in shard_paths[:12]:
            recs_d = unpack_afterstate_binary(zlib.decompress(sp.read_bytes()))
            for idxs in _bucketed_indices(recs_d, 64, rng):
                b_d = _collate_microbatch_v5([recs_d[j] for j in idxs], device)
                with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                    _, v_anti_d, v_pos_d, v_neg_d, aux_2b_d, _sym_l3_d, ax_pos_d, ax_neg_d = model.forward_board_train_g84(
                        b_d["ent"], b_d["pair"], b_d["glob"]
                    )
                aux_1b_d = model._activate_aux_1b(ax_pos_d.float())
                ax_pc = ax_pos_d[:, :3].float() - ax_pos_d[:, :3].float().mean(dim=-1, keepdim=True)
                ax_nc = ax_neg_d[:, :3].float() - ax_neg_d[:, :3].float().mean(dim=-1, keepdim=True)
                ax_nf = torch.stack([ax_nc[:, 2], ax_nc[:, 1], ax_nc[:, 0]], dim=-1)
                v_1b_d = torch.tanh(v_pos_d.float())
                pre_d = b_d["pre_node_idx"]
                qp_d = b_d["q_pad"].float()
                qsp_d = b_d["q_sym_pad"].float()
                km_d = b_d["k_mask"]
                qex_d = torch.softmax(torch.where(km_d, qp_d / SOFTMAX_TAU, torch.full_like(qp_d, -1e4)), dim=-1)
                vt_d = torch.tanh((0.40 * qsp_d[:, 0] + 0.45 * (qex_d * qsp_d).sum(dim=-1) + 0.15 * b_d["v_root"].float()) / VALUE_SCALE)
                l_vh = (
                    3.0 * F.smooth_l1_loss(v_1b_d, v_anti_d.float().detach(), beta=0.02)
                    + 1.2 * F.smooth_l1_loss(v_anti_d.float()[pre_d], vt_d, beta=0.06)
                    + 1.0 * ((v_pos_d.float() + v_neg_d.float()) ** 2).mean()
                    + 2.5 * F.smooth_l1_loss(aux_1b_d[:, :3], aux_2b_d[:, :3].float().detach(), beta=0.02)
                    + 1.0 * ((ax_pc - ax_nf) ** 2).mean()
                    + 1.0 * (-(b_d["aux6_pre"][:, :3].float() * F.log_softmax(ax_pos_d[pre_d, :3].float(), dim=-1)).sum(dim=-1).mean())
                )
                opt_vh.zero_grad(set_to_none=True)
                l_vh.backward()
                opt_vh.step()
            del recs_d
        for p in model.parameters():
            p.requires_grad = True
        v64_p = _evaluate_val_v5(model, val64_recs, device, microbatch=48)
        ckpt["state_dict"] = {k: v.detach().cpu() for k, v in model.state_dict().items()}
        ckpt["val64_metrics"] = v64_p
        torch.save(ckpt, ckpt_out)
        print(
            f"  -> After Polish: CRN64={v64_p['pair_auc_10']:.2f}% ValMAE={v64_p['val_mae']:.4f} "
            f"1B2B={v64_p['mae_1b_vs_2b']:.4f} Sym3_1B={v64_p['sym3_1b_mae']:.4f}",
            flush=True,
        )

    trt_cache = onnx_out.parent / ".trt_cache"
    if trt_cache.exists():
        for cf in trt_cache.glob(f"*{onnx_out.stem}*"):
            try:
                cf.unlink()
            except Exception:
                pass

    model.load_state_dict(ckpt["state_dict"])
    model.eval()
    b_chk = _collate_microbatch_v5(val64_recs[:16], device)
    es, ps, gs = swap_perspective_tensors(b_chk["ent"], b_chk["pair"], b_chk["glob"])
    with torch.inference_mode():
        _, vp, ap = model.forward_board(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        _, vn, an = model.forward_board(es, ps, gs)
        anti_err = float((vp + vn).abs().max().item())
        sym3_2b_err = float(
            max(
                (ap[:, 0] - an[:, 2]).abs().max().item(),
                (ap[:, 1] - an[:, 1]).abs().max().item(),
                (ap[:, 2] - an[:, 0]).abs().max().item(),
            )
        )

    export_afterstate_gen79_to_onnx(model, onnx_out, head_out)
    bm = ckpt["val64_metrics"]
    print(
        f"\n=== GEN 86 TRAINING & EXPORT COMPLETE ({(time.perf_counter()-t_train0)/60.0:.1f} min) ===\n"
        f"Params={n_params:,} ({n_params/1e6:.2f}M) | Exact PyTorch 2B: |V++V-|={anti_err:.2e}, |P3_swap|={sym3_2b_err:.2e}\n"
        f"Unbiased CRN64_G86: PairAUC={bm['pair_auc_10']:.2f}% (Contested={bm['pair_auc_10_contested']:.2f}%, SNR={bm['pair_auc_snr']:.2f}%)\n"
        f"  ValMAE={bm['val_mae']:.4f} (1B={bm['val_mae_1b']:.4f}) | 1B-vs-2B MAE={bm['mae_1b_vs_2b']:.4f} | "
        f"P3_MAE={bm['p3_mae']:.4f} | Sym3_1B_MAE={bm['sym3_1b_mae']:.4f}\n"
        f"Exported: {ckpt_out.name} | {onnx_out.name} ({_sha256_file(onnx_out)[:12]}) | {head_out.name} ({_sha256_file(head_out)[:12]})",
        flush=True,
    )


def dump_pt_ref_g86(args) -> None:
    """`--dump-pt-ref`: Pure PyTorch CUDA pass dumping 32-board FP32 reference values on `val_crn64_gen86.zbin`."""
    import torch
    from tools.headless_bb.ml.ranker_net import build_gen84_afterstate_10m, unpack_afterstate_binary
    from tools.headless_bb.ml.train_gen84 import _collate_microbatch_v5

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    ck = torch.load(pathlib.Path(args.out_ckpt), map_location=device, weights_only=False)
    model = build_gen84_afterstate_10m(dropout=0.0).to(device)
    model.load_state_dict(ck["state_dict"])
    model.eval()

    vpath = pathlib.Path(args.val_zbin)
    assert vpath.exists(), f"Missing {vpath}"
    val_recs = unpack_afterstate_binary(zlib.decompress(vpath.read_bytes()))[:32]
    b = _collate_microbatch_v5(val_recs, device)
    pre_n = b["pre_node_idx"]
    with torch.inference_mode():
        _, vr_pt, ax_pt = model.forward_board_1b(b["ent"][pre_n], b["pair"][pre_n], b["glob"][pre_n])
        v_pt = torch.tanh(vr_pt).float().cpu().numpy()
        ax_pt_np = ax_pt.float().cpu().numpy()

    ref_p = pathlib.Path(args.pt_ref_out)
    ref_p.parent.mkdir(parents=True, exist_ok=True)
    np.savez(
        ref_p,
        ent=b["ent"][pre_n].float().cpu().numpy(),
        pair=b["pair"][pre_n].float().cpu().numpy(),
        glob=b["glob"][pre_n].float().cpu().numpy(),
        v_pt=v_pt,
        ax_pt=ax_pt_np,
    )
    print(f"[Dump PT Ref G86] Saved 32-board FP32 PyTorch ref -> {ref_p}", flush=True)


def verify_onnx_trt_g86(args) -> None:
    """`--verify-onnx-only`: Pure Rust ORT TRT FP16 pass (ZERO PyTorch CUDA!) checking latency & 5-eco GPU symmetry."""
    import headless_bb_rs as rs
    from tools.headless_bb.engine import HeadlessBattle
    from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference
    from tools.headless_bb.plan_b_policy import serialize_public_live_json

    ox_p = pathlib.Path(args.out_onnx)
    hd_p = pathlib.Path(args.out_head)
    assert ox_p.exists() and hd_p.exists(), f"Missing exported ONNX/head: {ox_p} / {hd_p}"

    inf = Gen79AfterstateInference(onnx_path=ox_p, head_path=hd_p, prefer_trt=True)
    print(f"[Verify TRT FP16 G86] Loaded {ox_p.name} ({inf.ort_info})", flush=True)

    _ = rs.ort_benchmark_gpu([64, 128], 64, 20, "afterstate")
    b_res = json.loads(rs.ort_benchmark_gpu([1, 16, 64, 128], 64, 50, "afterstate"))["benchmarks"]
    by_b = {int(r["B"]): r for r in b_res}
    p50_64 = float(by_b[64]["p50_ms"])
    p50_128 = float(by_b[128]["p50_ms"])
    print(
        f"  [Latency N=64] B=1:{by_b[1]['p50_ms']:.3f}ms | B=16:{by_b[16]['p50_ms']:.3f}ms | "
        f"B=64 P50={p50_64:.3f}ms (gate <=4.5ms) | B=128 P50={p50_128:.3f}ms (gate <=8.8ms)",
        flush=True,
    )

    dev_raw = json.loads((DATA_DIR / "snapshots_dev_gen86.json").read_text("utf-8"))
    snaps = dev_raw.get("snapshots", dev_raw)
    items = list(sorted(snaps.items()))

    max_v_anti = 0.0
    max_p3_2b = 0.0
    max_pto_2b = 0.0
    max_p3_1b = 0.0
    max_psum = 0.0
    aux_dim = 0
    seen_fams = set()
    checked = 0
    for _k, s in items:
        fam = str(s.get("enemy_family", f"fam_{checked}"))
        if fam in seen_fams:
            continue
        seen_fams.add(fam)
        b = HeadlessBattle(s, rng_seed=42)
        actor = next((a for a in b.actors if a.alive and a.side == 0), b.actors[0])
        live_json, _ = serialize_public_live_json(b, actor)
        sym = json.loads(rs.ort_check_afterstate_dual_sym_gpu(live_json))
        aux_dim = int(sym["aux_dim"])
        max_v_anti = max(max_v_anti, float(sym["v_antisym_err"]))
        max_p3_2b = max(max_p3_2b, float(sym["pwin_loss_sym_err"]))
        max_pto_2b = max(max_pto_2b, float(sym["pto_sym_err"]))
        max_p3_1b = max(max_p3_1b, float(sym["pwin_loss_1b_err"]))
        max_psum = max(max_psum, float(sym["psum_err"]))
        print(
            f"  [5-Eco Sym #{checked+1} {fam}] aux_dim={aux_dim} v_anti={sym['v_antisym_err']:.2e} "
            f"p3_2b={sym['pwin_loss_sym_err']:.2e} pto_2b={sym['pto_sym_err']:.2e} "
            f"p3_1b={sym['pwin_loss_1b_err']:.4f} psum={sym['psum_err']:.2e}",
            flush=True,
        )
        checked += 1
        if checked >= 5:
            break

    ok_lat = p50_64 <= 4.5 and p50_128 <= 8.8
    ok_sym = (aux_dim == 6) and (max_v_anti == 0.0) and (max_p3_2b < 1e-4) and (max_pto_2b < 1e-4) and (max_psum < 2e-3)
    print(
        f"=== [STAGE 3.6a G86 RUST TRT GATES] lat={ok_lat} | sym={ok_sym} (checked={checked}, aux_dim={aux_dim}, "
        f"max_v_anti={max_v_anti:.2e}, max_p3_2b={max_p3_2b:.2e}, max_p3_1b={max_p3_1b:.4f}, max_psum={max_psum:.2e}) ===",
        flush=True,
    )
    assert ok_lat and ok_sym, "Stage 3.6a Rust TRT gate failed!"


def verify_parity_trt_g86(args) -> None:
    """`--verify-parity-only`: Pure Python ORT TRT FP16 pass (ZERO Rust ORT / PyTorch!) verifying FP32-vs-TRT parity."""
    appdata = os.environ.get("APPDATA", "")
    dll_dirs = []
    if appdata:
        for pyver in ("Python312", "Python311", "Python313"):
            sp = pathlib.Path(appdata) / "Python" / pyver / "site-packages"
            for rel in ("nvidia/cu13/bin/x86_64", "tensorrt_libs", "torch/lib"):
                d = sp / rel
                if d.is_dir():
                    dll_dirs.append(str(d))
                    try:
                        os.add_dll_directory(str(d))
                    except Exception:
                        pass
    if dll_dirs:
        os.environ["PATH"] = os.pathsep.join(dll_dirs) + os.pathsep + os.environ.get("PATH", "")

    import onnxruntime as ort

    ox_p = pathlib.Path(args.out_onnx)
    ref_p = pathlib.Path(args.pt_ref_out)
    assert ox_p.exists() and ref_p.exists(), f"Missing ONNX or PT ref: {ox_p} / {ref_p}"

    ref = np.load(ref_p)
    providers = [
        (
            "TensorrtExecutionProvider",
            {
                "trt_fp16_enable": True,
                "trt_layer_norm_fp32_fallback": True,
                "trt_engine_cache_enable": False,
            },
        ),
        "CUDAExecutionProvider",
        "CPUExecutionProvider",
    ]
    sess = ort.InferenceSession(str(ox_p), providers=providers)
    active_eps = sess.get_providers()
    print(f"[Verify Parity G86] Active providers={active_eps}", flush=True)
    assert "TensorrtExecutionProvider" in active_eps, f"Expected TensorrtExecutionProvider, got {active_eps}"
    _, vr_ort, ax_ort = sess.run(
        None,
        {
            "ent": ref["ent"].astype(np.float32),
            "pair": ref["pair"].astype(np.float32),
            "glob": ref["glob"].astype(np.float32),
        },
    )
    v_ort = np.tanh(vr_ort.astype(np.float32))
    v_pt = ref["v_pt"].astype(np.float32)
    ax_pt = ref["ax_pt"].astype(np.float32)
    max_val_err = float(np.abs(v_ort - v_pt).max())
    mean_val_err = float(np.abs(v_ort - v_pt).mean())
    max_aux_err = float(np.abs(ax_ort.astype(np.float32) - ax_pt).max())
    mean_aux_err = float(np.abs(ax_ort.astype(np.float32) - ax_pt).mean())
    ok_par = max_val_err <= 0.004
    print(
        f"  [PT FP32 vs TRT FP16 Parity G86] max_val_err={max_val_err:.5f} (mean={mean_val_err:.5f}, gate <=0.004) | "
        f"max_aux_err={max_aux_err:.5f} (mean={mean_aux_err:.5f}) | PASS={ok_par}",
        flush=True,
    )
    assert ok_par, f"Stage 3.6b TRT parity gate failed: max_val_err={max_val_err:.5f} > 0.004!"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--train-only", action="store_true")
    ap.add_argument("--dump-pt-ref", action="store_true")
    ap.add_argument("--verify-onnx-only", action="store_true")
    ap.add_argument("--verify-parity-only", action="store_true")

    ap.add_argument("--shard-dir", default="")
    ap.add_argument("--max-shards", type=int, default=0)
    ap.add_argument("--replay-dir", default="")
    ap.add_argument("--replay-shards", type=int, default=0)
    ap.add_argument("--val-zbin", required=True)
    ap.add_argument("--pt-ref-out", default="")

    ap.add_argument("--init-ckpt", default=str(DATA_DIR / "gen85_afterstate.pt"))
    ap.add_argument("--out-ckpt", default=str(DATA_DIR / "gen86_afterstate.pt"))
    ap.add_argument("--out-onnx", default=str(DATA_DIR / "gen86_afterstate.onnx"))
    ap.add_argument("--out-head", default=str(DATA_DIR / "gen86_afterstate_head.bin"))
    ap.add_argument("--epochs", type=int, default=6)
    ap.add_argument("--microbatch", type=int, default=64)
    ap.add_argument("--grad-accum", type=int, default=3)
    ap.add_argument("--lr", type=float, default=2.2e-4)
    ap.add_argument("--backbone-lr-mult", type=float, default=0.45)
    ap.add_argument("--val-weight", type=float, default=2.0)
    ap.add_argument("--aux-weight", type=float, default=1.6)
    ap.add_argument("--sym-mult", type=float, default=1.6)
    ap.add_argument("--z-blend", type=float, default=0.30)
    ap.add_argument("--dropout", type=float, default=0.06)
    ap.add_argument("--seed", type=int, default=8601)
    args = ap.parse_args()

    modes = [args.train_only, args.dump_pt_ref, args.verify_onnx_only, args.verify_parity_only]
    if sum(1 for m in modes if m) != 1:
        raise SystemExit("ERROR: Specify exactly ONE mode flag (strict single-GPU-process isolation!).")

    if args.train_only:
        train_and_export_g86(args)
    elif args.dump_pt_ref:
        dump_pt_ref_g86(args)
    elif args.verify_onnx_only:
        verify_onnx_trt_g86(args)
    elif args.verify_parity_only:
        verify_parity_trt_g86(args)


if __name__ == "__main__":
    main()
