#!/usr/bin/env python3
"""Gen 88 Stage 3 Trainer, Model Soup, ONNX Exporter & 3-Process Isolated Tier A Verifier (`train_gen88.py`).

Strict Single-GPU-Process Isolation (specify EXACTLY ONE mode flag per invocation):
  - `--train-only`: Pure PyTorch CUDA BF16 training:
      * Warm-starts `AfterstateNet` (`F_ENT=60`, `6L x 8H, d=320 ~10.1M`; optional `8L ~12.6M`) from
        `gen87_afterstate.pt` (`ent_in.0.weight[:, :54]` copied verbatim, `[:, 54:60]` zero-initialized).
      * `--cold-start-head`: Cold-starts `G88H` CPU dual-expert prior head 100% from scratch in `EI-1`!
      * `--freeze-mid-frac 0.20`: Freezes middle Transformer blocks (`blocks.1..4`) for first 20% steps, then unfreezes all.
      * Supports `Single Val` vs `--moe-val-head` (`Soft-Gated MoE Val` with exact `0.00e+00` antisymmetry).
  - `--soup-only`: Uniform or greedy `Model Soup` over `EI-2/3/4` checkpoints evaluated on `val_crn64_gen88.zbin`.
  - `--dump-pt-ref`: Pure PyTorch CUDA FP32 reference dump on 32 `val_crn64_gen88.zbin` boards.
  - `--verify-onnx-only`: Pure Rust ORT TRT FP16 Tier A gate (`B=64 <= 6.5 ms`, `B=128 <= 12.0 ms`, 5-eco `0.00e+00`, 2B swap `0.00e+00`).
  - `--verify-parity-only`: Pure Python ORT TRT FP16 Tier A gate (`max_val_err <= 0.004`).
"""
from __future__ import annotations

import argparse
import gc
import json
import math
import os
import pathlib
import queue
import struct
import sys
import threading
import time
import zlib
from typing import Dict, List

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
HBB_DIR = pathlib.Path(__file__).resolve().parents[1]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))
if str(HBB_DIR) not in sys.path:
    sys.path.insert(0, str(HBB_DIR))

from tools.headless_bb.ml.train_gen87 import (
    DATA_DIR,
    SOFTMAX_TAU,
    VALUE_SCALE,
    _bucketed_indices,
    _collate_microbatch_v5,
    _collect_shard_paths,
    _compute_losses_gen87,
    _evaluate_val_v5_g87,
    _sha256_file,
    _summarize_shard_v5,
)


def _warm_start_gen88(model, ckpt_path: pathlib.Path, device, cold_start_head: bool) -> str:
    """Lossless warm-start from `gen87_afterstate.pt` (54->60 zero-init cols 54..59) or Gen 88 ckpt.
    When `cold_start_head=True`, NEVER loads `delta_*` keys so `G88H` trains strictly from scratch!
    When model has `n_layers > src_layers`, zero-inits extra residual blocks for identity warm-start.
    """
    import torch
    from tools.headless_bb.ml.ranker_net import init_gen87_optional_heads_from_base, zero_init_residual_extra_layers

    ck = torch.load(ckpt_path, map_location=device, weights_only=False)
    sd = ck["state_dict"]
    own = model.state_dict()
    matched = {}
    expanded_ent = False
    expanded_delta = False
    skipped = []
    cold_skipped = 0

    for k, v in sd.items():
        if cold_start_head and k.startswith("delta_"):
            cold_skipped += 1
            continue
        if k == "ent_in.0.weight" and k in own and own[k].shape[0] == v.shape[0] and own[k].shape[1] > v.shape[1]:
            w_new = torch.zeros_like(own[k])
            w_new[:, : v.shape[1]] = v.to(w_new.dtype)
            matched[k] = w_new
            expanded_ent = True
            continue
        if (
            k == "delta_fc1.weight"
            and k in own
            and own[k].shape[0] == v.shape[0]
            and v.shape[1] == 1040
            and own[k].shape[1] == 1048
        ):
            w_new = torch.zeros_like(own[k])
            vt = v.to(w_new.dtype)
            w_new[:, 0:992] = vt[:, 0:992]
            w_new[:, 996:1028] = vt[:, 992:1024]
            w_new[:, 1032:1048] = vt[:, 1024:1040]
            matched[k] = w_new
            expanded_delta = True
            continue
        if k in own and own[k].shape == v.shape:
            matched[k] = v
        else:
            skipped.append(k)

    res = model.load_state_dict(matched, strict=False)
    missing_set = set(res.missing_keys)

    # Zero-jump init for MoE value expert if newly enabled (never overwrite cold-started G88H!)
    if model.use_moe_val_head and any(k.startswith(("val_head_attr.", "val_moe_gate.")) for k in missing_set):
        with torch.no_grad():
            if model.val_head_attr is not None:
                model.val_head_attr.load_state_dict(model.val_head.state_dict())
            if model.val_moe_gate is not None:
                for p in model.val_moe_gate.parameters():
                    p.mul_(0.1)

    src_layers = int(ck.get("cfg", {}).get("n_layers", 6))
    if model.n_layers > src_layers:
        zero_init_residual_extra_layers(model, base_layers=src_layers)

    return (
        f"matched={len(matched)}/{len(own)}, expanded_ent={expanded_ent}, expanded_delta_1040_to_1048={expanded_delta}, "
        f"cold_skipped_delta={cold_skipped}, extra_layers={max(0, model.n_layers - src_layers)}, skipped={len(skipped)}"
    )


def _export_and_check_g88(model, ckpt: dict, val64_recs: list, device, ckpt_out: pathlib.Path, onnx_out: pathlib.Path, head_out: pathlib.Path) -> None:
    import torch
    from tools.headless_bb.ml.ranker_net import export_afterstate_gen79_to_onnx, swap_perspective_tensors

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

    export_afterstate_gen79_to_onnx(model, onnx_out, head_out, head_magic="G88H")
    model.to(device)
    bm = ckpt["val64_metrics"]
    n_params = int(ckpt.get("n_params", sum(p.numel() for p in model.parameters())))
    print(
        f"\n=== GEN 88 EXPORT COMPLETE ===\n"
        f"Params={n_params:,} ({n_params/1e6:.2f}M) | L={model.n_layers} F_ENT={model.f_ent} | dual_head={model.use_dual_policy_head}(G88H) moe_val={model.use_moe_val_head}\n"
        f"Exact PyTorch 2B: |V++V-|={anti_err:.2e}, |P3_swap|={sym3_2b_err:.2e}\n"
        f"Unbiased CRN64_G88: PairAUC={bm['pair_auc_10']:.2f}% (Open={bm.get('pair_auc_open', 0.0):.2f}%, "
        f"Contested={bm['pair_auc_10_contested']:.2f}%, ConPwin={bm.get('pair_auc_10_contested_pwin', 0.0):.2f}%, "
        f"SNR={bm['pair_auc_snr']:.2f}%, Mirror={bm.get('mirror_auc_10', 0.0):.2f}%)\n"
        f"  ValPAUC={bm.get('val_pair_auc_10', 0.0):.2f}% (ConPwin={bm.get('val_pair_auc_10_contested_pwin', 0.0):.2f}%) | "
        f"ValMAE={bm['val_mae']:.4f} (1B={bm['val_mae_1b']:.4f}) | 1B-vs-2B MAE={bm['mae_1b_vs_2b']:.4f} | "
        f"P3_MAE={bm['p3_mae']:.4f} | Sym3_1B_MAE={bm['sym3_1b_mae']:.4f}\n"
        f"Exported: {ckpt_out.name} | {onnx_out.name} ({_sha256_file(onnx_out)[:12]}) | {head_out.name} ({_sha256_file(head_out)[:12]})",
        flush=True,
    )


def train_and_export_g88(args) -> None:
    import torch
    import torch.nn.functional as F
    from tools.headless_bb.ml.ranker_net import (
        F_CAND,
        F_ENT,
        F_GLOBAL,
        build_gen88_afterstate,
        unpack_afterstate_binary,
    )

    assert args.val_zbin, "--val-zbin is required for --train-only"
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(
        f"[Train Gen88/90 Pure-PyTorch] Device={device} ({torch.cuda.get_device_name(0) if device.type == 'cuda' else 'CPU'}) "
        f"| L={args.n_layers} F_ENT={F_ENT} F_CAND={F_CAND} dual_head={args.dual_policy_head} moe_val={args.moe_val_head} "
        f"cold_start_head={args.cold_start_head} freeze_mid_frac={args.freeze_mid_frac:.2f} freeze_all_blocks_frac={args.freeze_all_blocks_frac:.2f} "
        f"prior_anchor=(w={args.prior_anchor_weight:.2f}, ckpt={bool(args.prior_anchor_ckpt)}) "
        f"val_rank=(w={args.val_rank_weight:.2f}, beta={args.val_rank_beta:.1f}, delta={args.val_rank_delta:.3f}, cmult={args.val_rank_contested_mult:.1f})",
        flush=True,
    )

    shard_paths = _collect_shard_paths(args)
    assert shard_paths, f"No shards found in {args.shard_dir}"

    val64_path = pathlib.Path(args.val_zbin)
    assert val64_path.exists(), f"Missing {val64_path}"
    val64_recs = unpack_afterstate_binary(zlib.decompress(val64_path.read_bytes()))
    print(f"[Val Primary] {val64_path.name}: {len(val64_recs):,} nodes | {_summarize_shard_v5(val64_recs)}", flush=True)
    val2_path = pathlib.Path(args.val_zbin_2) if args.val_zbin_2 and pathlib.Path(args.val_zbin_2).exists() else None
    val2_recs = None
    if val2_path is not None:
        val2_recs = unpack_afterstate_binary(zlib.decompress(val2_path.read_bytes()))
        print(f"[Val Secondary] {val2_path.name}: {len(val2_recs):,} nodes | {_summarize_shard_v5(val2_recs)}", flush=True)
    val3_path = pathlib.Path(args.val_zbin_3) if args.val_zbin_3 and pathlib.Path(args.val_zbin_3).exists() else None
    val3_recs = None
    if val3_path is not None:
        val3_recs = unpack_afterstate_binary(zlib.decompress(val3_path.read_bytes()))
        print(f"[Val Tertiary] {val3_path.name}: {len(val3_recs):,} nodes | {_summarize_shard_v5(val3_recs)}", flush=True)
    val4_path = pathlib.Path(args.val_zbin_4) if args.val_zbin_4 and pathlib.Path(args.val_zbin_4).exists() else None
    val4_recs = None
    if val4_path is not None:
        val4_recs = unpack_afterstate_binary(zlib.decompress(val4_path.read_bytes()))
        print(f"[Val Quaternary] {val4_path.name}: {len(val4_recs):,} nodes | {_summarize_shard_v5(val4_recs)}", flush=True)

    cfg = {
        "d_model": 320,
        "n_heads": 8,
        "n_layers": int(args.n_layers),
        "d_ff": 1280,
        "head_hidden": 256,
        "f_ent": int(F_ENT),
        "f_cand": int(F_CAND),
        "f_global": F_GLOBAL,
        "aux_dim": 6,
        "shared_pair_bias": True,
        "use_dual_policy_head": bool(args.dual_policy_head),
        "use_moe_val_head": bool(args.moe_val_head),
    }
    model = build_gen88_afterstate(
        dropout=args.dropout,
        n_layers=args.n_layers,
        use_dual_policy_head=args.dual_policy_head,
        use_moe_val_head=args.moe_val_head,
        f_ent=F_ENT,
        f_cand=F_CAND,
    ).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    print(f"[Model Gen88/90] params={n_params:,} ({n_params/1e6:.2f}M)", flush=True)

    if args.init_ckpt and pathlib.Path(args.init_ckpt).exists():
        ws_msg = _warm_start_gen88(model, pathlib.Path(args.init_ckpt), device, cold_start_head=args.cold_start_head)
        print(f"[WarmStart G88/90] From {args.init_ckpt}: {ws_msg}", flush=True)

    anchor_model = None
    if args.prior_anchor_ckpt and float(args.prior_anchor_weight) > 0.0:
        ap_path = pathlib.Path(args.prior_anchor_ckpt)
        assert ap_path.exists(), f"Missing --prior-anchor-ckpt: {ap_path}"
        ack = torch.load(ap_path, map_location=device, weights_only=False)
        acfg = ack.get("cfg", {})
        anchor_model = build_gen88_afterstate(
            dropout=0.0,
            n_layers=int(acfg.get("n_layers", args.n_layers)),
            use_dual_policy_head=bool(acfg.get("use_dual_policy_head", True)),
            use_moe_val_head=bool(acfg.get("use_moe_val_head", False)),
            f_ent=int(acfg.get("f_ent", F_ENT)),
            f_cand=int(acfg.get("f_cand", F_CAND)),
        ).to(device)
        anchor_model.load_state_dict(ack["state_dict"])
        anchor_model.eval()
        for p in anchor_model.parameters():
            p.requires_grad_(False)
        print(
            f"[Prior Anchor-KL] Loaded frozen anchor {ap_path.name} "
            f"(f_ent={anchor_model.f_ent}, f_cand={anchor_model.f_cand}, w={args.prior_anchor_weight:.2f})",
            flush=True,
        )

    init_m = _evaluate_val_v5_g87(model, val64_recs, device, microbatch=48)
    print(
        f"[Init Eval Primary] CRN64={init_m['pair_auc_10']:.2f}%(open={init_m['pair_auc_open']:.2f}% "
        f"con={init_m['pair_auc_10_contested']:.2f}% conPwin={init_m['pair_auc_10_contested_pwin']:.2f}% "
        f"snr={init_m['pair_auc_snr']:.2f}% M={init_m['mirror_auc_10']:.1f}%) "
        f"ValPAUC={init_m['val_pair_auc_10']:.2f}%(pwin={init_m['val_pair_auc_10_contested_pwin']:.2f}%) "
        f"Top1={init_m['top1_gain']:+.2f}/{init_m['oracle_gain']:+.2f} "
        f"ValMAE={init_m['val_mae']:.4f} 1B2B={init_m['mae_1b_vs_2b']:.4f} P3MAE={init_m['p3_mae']:.4f}",
        flush=True,
    )
    if val2_recs is not None:
        init_m2 = _evaluate_val_v5_g87(model, val2_recs, device, microbatch=48)
        print(
            f"[Init Eval Secondary] CRN64={init_m2['pair_auc_10']:.2f}%(open={init_m2['pair_auc_open']:.2f}% "
            f"con={init_m2['pair_auc_10_contested']:.2f}% conPwin={init_m2['pair_auc_10_contested_pwin']:.2f}% "
            f"M={init_m2['mirror_auc_10']:.1f}%) ValPAUC={init_m2['val_pair_auc_10']:.2f}% "
            f"Top1={init_m2['top1_gain']:+.2f}/{init_m2['oracle_gain']:+.2f} "
            f"ValMAE={init_m2['val_mae']:.4f} 1B2B={init_m2['mae_1b_vs_2b']:.4f}",
            flush=True,
        )
    if val3_recs is not None:
        init_m3 = _evaluate_val_v5_g87(model, val3_recs, device, microbatch=48)
        print(
            f"[Init Eval Tertiary] CRN64={init_m3['pair_auc_10']:.2f}%(open={init_m3['pair_auc_open']:.2f}% "
            f"con={init_m3['pair_auc_10_contested']:.2f}% conPwin={init_m3['pair_auc_10_contested_pwin']:.2f}% "
            f"M={init_m3['mirror_auc_10']:.1f}%) ValPAUC={init_m3['val_pair_auc_10']:.2f}% "
            f"Top1={init_m3['top1_gain']:+.2f}/{init_m3['oracle_gain']:+.2f} "
            f"ValMAE={init_m3['val_mae']:.4f} 1B2B={init_m3['mae_1b_vs_2b']:.4f}",
            flush=True,
        )
    if val4_recs is not None:
        init_m4 = _evaluate_val_v5_g87(model, val4_recs, device, microbatch=48)
        print(
            f"[Init Eval Quaternary] CRN64={init_m4['pair_auc_10']:.2f}%(open={init_m4['pair_auc_open']:.2f}% "
            f"con={init_m4['pair_auc_10_contested']:.2f}% conPwin={init_m4['pair_auc_10_contested_pwin']:.2f}% "
            f"M={init_m4['mirror_auc_10']:.1f}%) ValPAUC={init_m4['val_pair_auc_10']:.2f}% "
            f"Top1={init_m4['top1_gain']:+.2f}/{init_m4['oracle_gain']:+.2f} "
            f"ValMAE={init_m4['val_mae']:.4f} 1B2B={init_m4['mae_1b_vs_2b']:.4f}",
            flush=True,
        )

    def _peek_zbin_n_recs(sp: pathlib.Path) -> int:
        with sp.open("rb") as f:
            head = f.read(256)
        raw_hdr = zlib.decompressobj().decompress(head, 16)
        if len(raw_hdr) >= 12:
            _magic, _ver, n_recs = struct.unpack_from("<3I", raw_hdr, 0)
            if _magic == 0x5A423832 and n_recs > 0:
                return int(n_recs)
        return len(unpack_afterstate_binary(zlib.decompress(sp.read_bytes())))

    est_ep_nodes = sum(_peek_zbin_n_recs(sp) for sp in shard_paths)
    steps_per_ep = max(1, est_ep_nodes // (args.microbatch * args.grad_accum))
    total_steps = max(100, steps_per_ep * args.epochs)
    warmup_steps = max(20, int(0.06 * total_steps))
    if args.freeze_all_blocks_frac > 0.0:
        unfreeze_step = int(args.freeze_all_blocks_frac * total_steps)
        freeze_block_prefixes = tuple(f"blocks.{i}." for i in range(args.n_layers))
    else:
        unfreeze_step = int(args.freeze_mid_frac * total_steps) if args.freeze_mid_frac > 0.0 else 0
        freeze_block_prefixes = tuple(f"blocks.{i}." for i in range(1, max(2, args.n_layers - 1)))

    fast_params = []
    base_params = []
    for nm, p in model.named_parameters():
        is_head = nm.startswith(("ent_in.", "aux_head.", "delta_", "val_head", "val_moe_gate."))
        if is_head:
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

    def _set_mid_frozen(frozen: bool) -> None:
        for nm, p in model.named_parameters():
            if nm.startswith(freeze_block_prefixes):
                p.requires_grad = not frozen

    mid_frozen = unfreeze_step > 0
    if mid_frozen:
        _set_mid_frozen(True)
        print(f"[EI-1 Phase Freeze] Froze blocks {freeze_block_prefixes} until step {unfreeze_step}/{total_steps}", flush=True)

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

    def _calc_sel_score(m: Dict[str, float]) -> float:
        ev = [x for x in (m["pale_auc_10"], m["liv_auc_10"], m["beast_auc_10"], m["mirror_auc_10"]) if x > 1.0]
        emin = min(ev) if ev else m["pair_auc_10"]
        return (
            0.55 * (0.5 * m["pair_auc_10"] + 0.5 * m["pair_auc_10_contested"])
            + 0.25 * emin
            + 0.10 * m["top1_gain"]
            - 60.0 * m["val_mae"]
            - 45.0 * m["p3_mae"]
            - 120.0 * max(0.0, m["mae_1b_vs_2b"] - 0.0045)
        )

    ep2_ref_metrics = None
    ep2_ref_sel = None
    if args.ep2_prune_ref_ckpt and pathlib.Path(args.ep2_prune_ref_ckpt).exists():
        ref_ck = torch.load(args.ep2_prune_ref_ckpt, map_location="cpu", weights_only=False)
        if "val64_metrics" in ref_ck:
            ep2_ref_metrics = ref_ck["val64_metrics"]
            ep2_ref_sel = _calc_sel_score(ep2_ref_metrics)
            print(
                f"[Ep02-Prune] Ref={pathlib.Path(args.ep2_prune_ref_ckpt).name} | "
                f"ref_sel={ep2_ref_sel:.3f} ref_CRN64={ep2_ref_metrics['pair_auc_10']:.2f}% "
                f"ref_ValMAE={ep2_ref_metrics['val_mae']:.4f}",
                flush=True,
            )

    best_score = -1e9
    best_v64_seen = None
    best_crn64_seen = -1e9
    best_val_mae_seen = 1e9
    rng = np.random.default_rng(args.seed)
    t_train0 = time.perf_counter()
    global_opt_step = 0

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

        loss_acc = {"tot": 0.0, "kl": 0.0, "pair": 0.0, "val": 0.0, "aux": 0.0, "vrank": 0.0, "p_anchor": 0.0}
        loss_cnt = 0
        ep_nodes = 0
        ep_states = 0
        accum_i = 0
        peak_vram_gb = 0.0
        ep_zb = float(args.z_blend) * (0.5 + 0.5 * (ep / max(1, args.epochs)))

        opt.zero_grad(set_to_none=True)
        if device.type == "cuda":
            torch.cuda.reset_peak_memory_stats()

        scale_ent_old60 = (model.ent_in[0].weight.shape[1] > 60) and (float(args.backbone_lr_mult) < 1.0)

        def _opt_step_with_ent60_protection() -> None:
            if scale_ent_old60:
                w_pre60 = model.ent_in[0].weight.data[:, :60].detach().clone()
                opt.step()
                model.ent_in[0].weight.data[:, :60].lerp_(w_pre60, 1.0 - float(args.backbone_lr_mult))
            else:
                opt.step()

        def _train_on_records(recs: List[Dict[str, object]], cur_zb: float) -> None:
            nonlocal accum_i, ep_nodes, ep_states, loss_cnt, peak_vram_gb, global_opt_step, mid_frozen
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
                    loss, m = _compute_losses_gen87(
                        model,
                        batch,
                        use_bf16=(device.type == "cuda"),
                        val_weight=args.val_weight,
                        aux_weight=args.aux_weight,
                        sym_mult=args.sym_mult,
                        z_blend=cur_zb,
                        precontact_boost=args.precontact_boost,
                        val_rank_weight=args.val_rank_weight,
                        val_rank_beta=args.val_rank_beta,
                        val_rank_delta=args.val_rank_delta,
                        val_rank_contested_mult=args.val_rank_contested_mult,
                        anchor_model=anchor_model,
                        prior_anchor_weight=args.prior_anchor_weight,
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
                    _opt_step_with_ent60_protection()
                    sched.step()
                    opt.zero_grad(set_to_none=True)
                    accum_i = 0
                    global_opt_step += 1
                    if mid_frozen and global_opt_step >= unfreeze_step:
                        _set_mid_frozen(False)
                        mid_frozen = False
                        print(f"  [Unfreeze] Unfroze all Transformer blocks at step {global_opt_step}", flush=True)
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
            _opt_step_with_ent60_protection()
            sched.step()
            opt.zero_grad(set_to_none=True)
            global_opt_step += 1

        v64 = _evaluate_val_v5_g87(model, val64_recs, device, microbatch=48)
        ep_dt = time.perf_counter() - ep_t0
        cur_lr = opt.param_groups[-1]["lr"]
        print(
            f"[G90 Ep {ep:02d}/{args.epochs:02d} {ep_dt:5.1f}s zb={ep_zb:.2f} | nd={ep_nodes:,} st={ep_states:,} VRAM={peak_vram_gb:.2f}GB lr={cur_lr:.2e}] "
            f"L={loss_acc['tot']/max(1,loss_cnt):.3f}(kl={loss_acc['kl']/max(1,loss_cnt):.3f} pr={loss_acc['pair']/max(1,loss_cnt):.3f} "
            f"v={loss_acc['val']/max(1,loss_cnt):.3f} ax={loss_acc['aux']/max(1,loss_cnt):.3f} "
            f"vrank={loss_acc['vrank']/max(1,loss_cnt):.3f} pa={loss_acc['p_anchor']/max(1,loss_cnt):.4f}) | "
            f"CRN64={v64['pair_auc_10']:.2f}%(open={v64['pair_auc_open']:.2f}% con={v64['pair_auc_10_contested']:.2f}% "
            f"conPwin={v64['pair_auc_10_contested_pwin']:.2f}% snr={v64['pair_auc_snr']:.2f}% "
            f"P={v64['pale_auc_10']:.1f}% L={v64['liv_auc_10']:.1f}% B={v64['beast_auc_10']:.1f}% M={v64['mirror_auc_10']:.1f}%) "
            f"ValPAUC={v64['val_pair_auc_10']:.2f}%(pwin={v64['val_pair_auc_10_contested_pwin']:.2f}%) "
            f"Top1={v64['top1_gain']:+.2f}/{v64['oracle_gain']:+.2f} "
            f"ValMAE={v64['val_mae']:.4f} 1B2B={v64['mae_1b_vs_2b']:.4f} P3={v64['p3_mae']:.4f} Sym3={v64['sym3_1b_mae']:.4f}",
            flush=True,
        )
        v64_2 = None
        if val2_recs is not None:
            v64_2 = _evaluate_val_v5_g87(model, val2_recs, device, microbatch=48)
            print(
                f"  [Val2 Ep {ep:02d}] CRN64={v64_2['pair_auc_10']:.2f}%(con={v64_2['pair_auc_10_contested']:.2f}% "
                f"conPwin={v64_2['pair_auc_10_contested_pwin']:.2f}% M={v64_2['mirror_auc_10']:.1f}%) "
                f"ValPAUC={v64_2['val_pair_auc_10']:.2f}%(pwin={v64_2['val_pair_auc_10_contested_pwin']:.2f}%) "
                f"Top1={v64_2['top1_gain']:+.2f}/{v64_2['oracle_gain']:+.2f} "
                f"ValMAE={v64_2['val_mae']:.4f} 1B2B={v64_2['mae_1b_vs_2b']:.4f}",
                flush=True,
            )
        v64_3 = None
        if val3_recs is not None:
            v64_3 = _evaluate_val_v5_g87(model, val3_recs, device, microbatch=48)
            print(
                f"  [Val3 Ep {ep:02d}] CRN64={v64_3['pair_auc_10']:.2f}%(con={v64_3['pair_auc_10_contested']:.2f}% "
                f"conPwin={v64_3['pair_auc_10_contested_pwin']:.2f}% M={v64_3['mirror_auc_10']:.1f}%) "
                f"ValPAUC={v64_3['val_pair_auc_10']:.2f}%(pwin={v64_3['val_pair_auc_10_contested_pwin']:.2f}%) "
                f"Top1={v64_3['top1_gain']:+.2f}/{v64_3['oracle_gain']:+.2f} "
                f"ValMAE={v64_3['val_mae']:.4f} 1B2B={v64_3['mae_1b_vs_2b']:.4f}",
                flush=True,
            )
        if val4_recs is not None:
            v64_4 = _evaluate_val_v5_g87(model, val4_recs, device, microbatch=48)
            print(
                f"  [Val4 Ep {ep:02d}] CRN64={v64_4['pair_auc_10']:.2f}%(con={v64_4['pair_auc_10_contested']:.2f}% "
                f"conPwin={v64_4['pair_auc_10_contested_pwin']:.2f}% M={v64_4['mirror_auc_10']:.1f}%) "
                f"ValPAUC={v64_4['val_pair_auc_10']:.2f}%(pwin={v64_4['val_pair_auc_10_contested_pwin']:.2f}%) "
                f"Top1={v64_4['top1_gain']:+.2f}/{v64_4['oracle_gain']:+.2f} "
                f"ValMAE={v64_4['val_mae']:.4f} 1B2B={v64_4['mae_1b_vs_2b']:.4f}",
                flush=True,
            )

        sel = _calc_sel_score(v64)
        best_crn64_seen = max(best_crn64_seen, float(v64["pair_auc_10"]))
        best_val_mae_seen = min(best_val_mae_seen, float(v64["val_mae"]))
        if sel > best_score:
            best_score = sel
            best_v64_seen = dict(v64)
            torch.save(
                {
                    "version": 12,
                    "gen": 88,
                    "arch": f"HexAfterstateNetGen88_{args.n_layers}L",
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
                f"  -> Saved NEW BEST Gen88 ({ckpt_out.name}: sel={sel:.3f}, CRN64={v64['pair_auc_10']:.2f}%, "
                f"Mirror={v64['mirror_auc_10']:.1f}%, ValMAE={v64['val_mae']:.4f}, 1B2B={v64['mae_1b_vs_2b']:.4f})",
                flush=True,
            )

        if ep == 2 and ep2_ref_metrics is not None and ep2_ref_sel is not None:
            ref_crn = float(ep2_ref_metrics["pair_auc_10"])
            ref_mae = float(ep2_ref_metrics["val_mae"])
            b_crn = float(best_v64_seen["pair_auc_10"]) if best_v64_seen else best_crn64_seen
            b_mae = float(best_v64_seen["val_mae"]) if best_v64_seen else best_val_mae_seen
            sel_lag = ep2_ref_sel - best_score
            crn_lag = ref_crn - b_crn
            prune_hit = (sel_lag > 0.3) or (crn_lag >= 0.4 and b_mae >= ref_mae)
            print(
                f"[Ep02-Prune-Check] best_sel={best_score:.3f} vs ref={ep2_ref_sel:.3f} (lag={sel_lag:+.3f}) | "
                f"best_CRN64={b_crn:.2f}% vs ref={ref_crn:.2f}% (lag={crn_lag:+.2f}pp) | "
                f"best_ValMAE={b_mae:.4f} vs ref={ref_mae:.4f} -> {'PRUNE' if prune_hit else 'KEEP'}",
                flush=True,
            )
            if prune_hit:
                print("[Ep02-Prune] Pruning arm cleanly after Ep 02 (exit code 42).", flush=True)
                sys.exit(42)

    # Frozen-backbone 1B-vs-2B symmetry polish if needed
    ckpt = torch.load(ckpt_out, map_location=device, weights_only=False)
    model.load_state_dict(ckpt["state_dict"])
    if float(ckpt["val64_metrics"]["mae_1b_vs_2b"]) > 0.0045 or float(ckpt["val64_metrics"]["sym3_1b_mae"]) > 0.004:
        print("[1B-DualHead Polish] Running frozen-backbone val/moe/aux 1B symmetry refinement...", flush=True)
        for nm, p in model.named_parameters():
            p.requires_grad = nm.startswith(("val_head", "val_moe_gate.", "aux_head."))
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
        v64_p = _evaluate_val_v5_g87(model, val64_recs, device, microbatch=48)
        ckpt["state_dict"] = {k: v.detach().cpu() for k, v in model.state_dict().items()}
        ckpt["val64_metrics"] = v64_p
        torch.save(ckpt, ckpt_out)
        print(
            f"  -> After Polish: CRN64={v64_p['pair_auc_10']:.2f}% ValMAE={v64_p['val_mae']:.4f} "
            f"1B2B={v64_p['mae_1b_vs_2b']:.4f} Sym3_1B={v64_p['sym3_1b_mae']:.4f}",
            flush=True,
        )

    _export_and_check_g88(model, ckpt, val64_recs, device, ckpt_out, onnx_out, head_out)
    if args.pt_ref_out:
        out_json = {"ckpt": str(ckpt_out), val64_path.name: ckpt["val64_metrics"]}
        if val2_recs is not None and val2_path is not None:
            out_json[val2_path.name] = _evaluate_val_v5_g87(model, val2_recs, device, microbatch=48)
        if val3_recs is not None and val3_path is not None:
            out_json[val3_path.name] = _evaluate_val_v5_g87(model, val3_recs, device, microbatch=48)
        if val4_recs is not None and val4_path is not None:
            out_json[val4_path.name] = _evaluate_val_v5_g87(model, val4_recs, device, microbatch=48)
        ref_out_p = pathlib.Path(args.pt_ref_out)
        ref_out_p.parent.mkdir(parents=True, exist_ok=True)
        ref_out_p.write_text(json.dumps(out_json, indent=2), encoding="utf-8")
        print(f"[Train Quad-Val Summary] Saved {len(out_json)-1} val dict(s) -> {ref_out_p}", flush=True)
    print(f"Total training wall: {(time.perf_counter()-t_train0)/60.0:.1f} min", flush=True)


def export_step0_g90(args) -> None:
    """Zero-init warm-start export (`gen88 60/32` -> `gen90_step0 68/36`) with zero SGD steps."""
    import torch
    from tools.headless_bb.ml.ranker_net import (
        F_CAND,
        F_ENT,
        F_GLOBAL,
        build_gen88_afterstate,
        export_afterstate_gen79_to_onnx,
    )

    assert args.init_ckpt and pathlib.Path(args.init_ckpt).exists(), f"Missing --init-ckpt: {args.init_ckpt}"
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    cfg = {
        "d_model": 320,
        "n_heads": 8,
        "n_layers": int(args.n_layers),
        "d_ff": 1280,
        "head_hidden": 256,
        "f_ent": int(F_ENT),
        "f_cand": int(F_CAND),
        "f_global": F_GLOBAL,
        "aux_dim": 6,
        "shared_pair_bias": True,
        "use_dual_policy_head": bool(args.dual_policy_head),
        "use_moe_val_head": bool(args.moe_val_head),
    }
    model = build_gen88_afterstate(
        dropout=0.0,
        n_layers=args.n_layers,
        use_dual_policy_head=args.dual_policy_head,
        use_moe_val_head=args.moe_val_head,
        f_ent=F_ENT,
        f_cand=F_CAND,
    ).to(device)
    ws_msg = _warm_start_gen88(model, pathlib.Path(args.init_ckpt), device, cold_start_head=False)
    print(f"[Export Step0 G90] WarmStart from {args.init_ckpt}: {ws_msg}", flush=True)
    ckpt_out = pathlib.Path(args.out_ckpt)
    onnx_out = pathlib.Path(args.out_onnx)
    head_out = pathlib.Path(args.out_head)
    ckpt_out.parent.mkdir(parents=True, exist_ok=True)
    onnx_out.parent.mkdir(parents=True, exist_ok=True)
    head_out.parent.mkdir(parents=True, exist_ok=True)
    n_params = sum(p.numel() for p in model.parameters())
    torch.save(
        {
            "version": 12,
            "gen": 90,
            "arch": f"HexAfterstateNetGen90_{args.n_layers}L_Step0",
            "value_scale": VALUE_SCALE,
            "softmax_tau": SOFTMAX_TAU,
            "cfg": cfg,
            "state_dict": {k: v.detach().cpu() for k, v in model.state_dict().items()},
            "n_params": n_params,
        },
        ckpt_out,
    )
    export_afterstate_gen79_to_onnx(model, onnx_out, head_out, head_magic="G88H")
    print(
        f"[Export Step0 G90] Saved {ckpt_out.name} ({n_params:,} params) | "
        f"{onnx_out.name} ({onnx_out.stat().st_size:,} B) | {head_out.name} ({head_out.stat().st_size:,} B)",
        flush=True,
    )


def run_soup_g88(args) -> None:
    """Uniform or greedy Model Soup over Gen 88 / Gen 89 checkpoints + triple-val CRN64 eval + ONNX/Head export."""
    import torch
    from tools.headless_bb.ml.ranker_net import build_gen88_afterstate, unpack_afterstate_binary

    paths = [pathlib.Path(x.strip()) for x in args.soup_ckpts.split(",") if x.strip()]
    assert len(paths) >= 2, f"Need >=2 checkpoints for Model Soup, got {paths}"
    ckpts = [torch.load(p, map_location="cpu", weights_only=False) for p in paths]
    cfg = dict(ckpts[0].get("cfg", {}))
    n_layers = int(cfg.get("n_layers", 6))
    dual_p = bool(cfg.get("use_dual_policy_head", True))
    moe_v = bool(cfg.get("use_moe_val_head", False))
    f_ent = int(cfg.get("f_ent", 60))
    f_cand = int(cfg.get("f_cand", 32))

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    model = build_gen88_afterstate(
        dropout=0.0,
        n_layers=n_layers,
        use_dual_policy_head=dual_p,
        use_moe_val_head=moe_v,
        f_ent=f_ent,
        f_cand=f_cand,
    ).to(device)
    assert args.val_zbin
    val1_path = pathlib.Path(args.val_zbin)
    val64_recs = unpack_afterstate_binary(zlib.decompress(val1_path.read_bytes()))
    val2_path = pathlib.Path(args.val_zbin_2) if args.val_zbin_2 and pathlib.Path(args.val_zbin_2).exists() else None
    val2_recs = unpack_afterstate_binary(zlib.decompress(val2_path.read_bytes())) if val2_path is not None else None
    val3_path = pathlib.Path(args.val_zbin_3) if args.val_zbin_3 and pathlib.Path(args.val_zbin_3).exists() else None
    val3_recs = unpack_afterstate_binary(zlib.decompress(val3_path.read_bytes())) if val3_path is not None else None
    val4_path = pathlib.Path(args.val_zbin_4) if args.val_zbin_4 and pathlib.Path(args.val_zbin_4).exists() else None
    val4_recs = unpack_afterstate_binary(zlib.decompress(val4_path.read_bytes())) if val4_path is not None else None

    def _avg_sd(weights):
        ws = [float(x) for x in weights]
        s = sum(ws)
        ws = [x / s for x in ws]
        out = {}
        for k, v0 in ckpts[0]["state_dict"].items():
            if v0.is_floating_point():
                acc = v0.float() * ws[0]
                for wi, ck in zip(ws[1:], ckpts[1:]):
                    acc = acc + ck["state_dict"][k].float() * wi
                out[k] = acc.to(v0.dtype)
            else:
                out[k] = v0.clone()
        return out, ws

    def _score_m(m):
        mir = m["mirror_auc_10"] if m["mirror_auc_10"] > 1.0 else m["pair_auc_10"]
        return 0.55 * (0.5 * m["pair_auc_10"] + 0.5 * m["pair_auc_10_contested"]) + 0.25 * mir + 0.08 * m["top1_gain"] - 60.0 * m["val_mae"] - 45.0 * m["p3_mae"]

    if args.soup_weights:
        cand_weights = [[float(x) for x in args.soup_weights.split(",")]]
    else:
        # Compare uniform soup, recency-weighted soup, anti-regression anchored soup, and individual checkpoints
        m_n = len(ckpts)
        raw_cands: List[List[float]] = [[1.0] * m_n]
        if m_n == 4:
            raw_cands.extend([
                [0.15, 0.15, 0.30, 0.40],
                [0.10, 0.20, 0.30, 0.40],
                [0.10, 0.15, 0.25, 0.50],
                [0.0, 0.20, 0.35, 0.45],
                [0.0, 0.0, 0.0, 1.0],
                [1.0, 0.0, 0.0, 0.0],
            ])
        elif m_n == 3:
            # Gen 89 [Anchor0, EI1, EI2] comprehensive soup grid
            raw_cands.extend([
                [0.20, 0.30, 0.50],
                [0.30, 0.25, 0.45],
                [0.40, 0.20, 0.40],
                [0.50, 0.20, 0.30],
                [0.15, 0.35, 0.50],
                [0.35, 0.35, 0.30],
                [0.0, 0.35, 0.65],
                [0.0, 0.0, 1.0],
                [0.0, 1.0, 0.0],
                [1.0, 0.0, 0.0],
            ])
        elif m_n == 2:
            # Gen 89 [Anchor0, EI1] soup grid
            raw_cands.extend([
                [0.25, 0.75],
                [0.35, 0.65],
                [0.50, 0.50],
                [0.65, 0.35],
                [0.0, 1.0],
                [1.0, 0.0],
            ])
        # Deduplicate normalized weight vectors while preserving order
        seen_w = set()
        cand_weights = []
        for cw in raw_cands:
            s = sum(float(x) for x in cw)
            wn = tuple(round(float(x) / max(1e-12, s), 6) for x in cw)
            if wn not in seen_w:
                seen_w.add(wn)
                cand_weights.append(cw)

    min_con_floor = float(args.min_contested_auc or 0.0)
    best_key = (-1, -1e9)
    best_sd = None
    best_w = None
    best_v64 = None
    best_val_all: Dict[str, Dict[str, float]] = {}
    best_meets_floor = False

    for cw in cand_weights:
        sd_c, w_norm = _avg_sd(cw)
        model.load_state_dict(sd_c)
        v64 = _evaluate_val_v5_g87(model, val64_recs, device, microbatch=48)
        sc1 = _score_m(v64)
        cur_val_all: Dict[str, Dict[str, float]] = {val1_path.name: v64}
        extra_s = ""
        v64_2 = None
        v64_3 = None
        v64_4 = None
        if val2_recs is not None and val2_path is not None:
            v64_2 = _evaluate_val_v5_g87(model, val2_recs, device, microbatch=48)
            cur_val_all[val2_path.name] = v64_2
            extra_s += (
                f" | Val2: CRN64={v64_2['pair_auc_10']:.2f}% Con={v64_2['pair_auc_10_contested']:.2f}% "
                f"ConPwin={v64_2['pair_auc_10_contested_pwin']:.2f}% ValMAE={v64_2['val_mae']:.4f}"
            )
        if val3_recs is not None and val3_path is not None:
            v64_3 = _evaluate_val_v5_g87(model, val3_recs, device, microbatch=48)
            cur_val_all[val3_path.name] = v64_3
            extra_s += (
                f" | Val3: CRN64={v64_3['pair_auc_10']:.2f}% ConPwin={v64_3['pair_auc_10_contested_pwin']:.2f}% "
                f"ValMAE={v64_3['val_mae']:.4f}"
            )
        if val4_recs is not None and val4_path is not None:
            v64_4 = _evaluate_val_v5_g87(model, val4_recs, device, microbatch=48)
            cur_val_all[val4_path.name] = v64_4
            extra_s += (
                f" | Val4: CRN64={v64_4['pair_auc_10']:.2f}% ValMAE={v64_4['val_mae']:.4f}"
            )

        if v64_2 is not None and v64_3 is not None and v64_4 is not None:
            sc = 0.35 * sc1 + 0.30 * _score_m(v64_2) + 0.20 * _score_m(v64_3) + 0.15 * _score_m(v64_4)
        elif v64_2 is not None and v64_3 is not None:
            sc = 0.50 * sc1 + 0.30 * _score_m(v64_2) + 0.20 * _score_m(v64_3)
        elif v64_2 is not None:
            sc = 0.65 * sc1 + 0.35 * _score_m(v64_2)
        elif v64_3 is not None:
            sc = 0.65 * sc1 + 0.35 * _score_m(v64_3)
        else:
            sc = sc1

        if min_con_floor > 0.0:
            if int(v64.get("n_contested_pwin_pairs", 0)) > 0:
                meets_floor = (
                    float(v64["pair_auc_10_contested_pwin"]) >= min_con_floor
                    and float(v64["pair_auc_10_contested"]) >= min_con_floor
                )
            else:
                meets_floor = float(v64["pair_auc_10_contested"]) >= min_con_floor
            floor_s = f" floor>={min_con_floor:.1f}%:{'OK' if meets_floor else 'MISS'}"
        else:
            meets_floor = True
            floor_s = ""

        print(
            f"  [Soup cand w={[round(x,2) for x in w_norm]}] CRN64={v64['pair_auc_10']:.2f}% "
            f"Con={v64['pair_auc_10_contested']:.2f}% ConPwin={v64['pair_auc_10_contested_pwin']:.2f}% "
            f"ValPAUC={v64['val_pair_auc_10']:.2f}%(pwin={v64['val_pair_auc_10_contested_pwin']:.2f}%) "
            f"M={v64['mirror_auc_10']:.1f}% Top1={v64['top1_gain']:+.2f} "
            f"ValMAE={v64['val_mae']:.4f} 1B2B={v64['mae_1b_vs_2b']:.4f}{extra_s}{floor_s} score={sc:.3f}",
            flush=True,
        )
        cand_key = (1 if meets_floor else 0, sc)
        if cand_key > best_key:
            best_key = cand_key
            best_sd = sd_c
            best_w = w_norm
            best_v64 = v64
            best_val_all = cur_val_all
            best_meets_floor = meets_floor

    if min_con_floor > 0.0 and not best_meets_floor:
        print(
            f"[Model Soup G88] WARNING: No soup candidate met --min-contested-auc={min_con_floor:.2f}%; "
            f"falling back to highest composite score.",
            flush=True,
        )

    ckpt_out = pathlib.Path(args.out_ckpt)
    onnx_out = pathlib.Path(args.out_onnx)
    head_out = pathlib.Path(args.out_head)
    ckpt_out.parent.mkdir(parents=True, exist_ok=True)
    soup_ckpt = {
        "version": 12,
        "gen": 88,
        "arch": f"HexAfterstateNetGen88_{n_layers}L_Soup",
        "cfg": cfg,
        "soup_sources": [p.name for p in paths],
        "soup_weights": best_w,
        "min_contested_auc": min_con_floor,
        "meets_contested_floor": best_meets_floor,
        "state_dict": best_sd,
        "val64_metrics": best_v64,
        "val_metrics_all": best_val_all,
        "n_params": sum(p.numel() for p in model.parameters()),
    }
    torch.save(soup_ckpt, ckpt_out)
    print(
        f"[Model Soup G88] Selected w={[round(x,3) for x in best_w]} from {[p.name for p in paths]} "
        f"(meets_floor={best_meets_floor}, score={best_key[1]:.3f})",
        flush=True,
    )
    _export_and_check_g88(model, soup_ckpt, val64_recs, device, ckpt_out, onnx_out, head_out)
    if args.pt_ref_out:
        out_json = {
            "ckpt": str(ckpt_out),
            "soup_sources": [p.name for p in paths],
            "soup_weights": best_w,
            "min_contested_auc": min_con_floor,
            "meets_contested_floor": best_meets_floor,
        }
        out_json.update(best_val_all)
        ref_out_p = pathlib.Path(args.pt_ref_out)
        ref_out_p.parent.mkdir(parents=True, exist_ok=True)
        ref_out_p.write_text(json.dumps(out_json, indent=2), encoding="utf-8")
        print(f"[Model Soup Triple-Val Summary] Saved {len(best_val_all)} val dict(s) -> {ref_out_p}", flush=True)


def dump_pt_ref_g88(args) -> None:
    """Process 1/3: Pure PyTorch CUDA FP32 reference dump on 32 `val_crn64_gen88.zbin` boards."""
    import torch
    from tools.headless_bb.ml.ranker_net import build_gen88_afterstate, unpack_afterstate_binary

    assert args.val_zbin
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    ck = torch.load(pathlib.Path(args.out_ckpt), map_location=device, weights_only=False)
    cfg = ck.get("cfg", {})
    model = build_gen88_afterstate(
        dropout=0.0,
        n_layers=int(cfg.get("n_layers", 6)),
        use_dual_policy_head=bool(cfg.get("use_dual_policy_head", True)),
        use_moe_val_head=bool(cfg.get("use_moe_val_head", False)),
        f_ent=int(cfg.get("f_ent", 60)),
        f_cand=int(cfg.get("f_cand", 32)),
    ).to(device)
    model.load_state_dict(ck["state_dict"])
    model.eval()

    val_recs = unpack_afterstate_binary(zlib.decompress(pathlib.Path(args.val_zbin).read_bytes()))[:32]
    b = _collate_microbatch_v5(val_recs, device)
    pre_n = b["pre_node_idx"]
    ent_pre = b["ent"][pre_n][..., : int(model.f_ent)]
    with torch.inference_mode():
        _, vr_pt, ax_pt = model.forward_board_1b(ent_pre, b["pair"][pre_n], b["glob"][pre_n])
        v_pt = torch.tanh(vr_pt).float().cpu().numpy()
        ax_pt_np = ax_pt.float().cpu().numpy()

    ref_p = pathlib.Path(args.pt_ref_out)
    ref_p.parent.mkdir(parents=True, exist_ok=True)
    np.savez(
        ref_p,
        ent=ent_pre.float().cpu().numpy(),
        pair=b["pair"][pre_n].float().cpu().numpy(),
        glob=b["glob"][pre_n].float().cpu().numpy(),
        v_pt=v_pt,
        ax_pt=ax_pt_np,
    )
    print(f"[Dump PT Ref G88/90] Saved 32-board FP32 PyTorch ref (F_ENT={ent_pre.shape[-1]}) -> {ref_p}", flush=True)


def verify_onnx_trt_g88(args) -> None:
    """Process 2/3: Pure Rust ORT TRT FP16 Tier A gate (`B=64 <= 6.5 ms`, `B=128 <= 12.0 ms`, 5-eco `0.00e+00`, 2B swap `0.00e+00`)."""
    import headless_bb_rs as rs
    from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference

    ox_p = pathlib.Path(args.out_onnx)
    hd_p = pathlib.Path(args.out_head)
    assert ox_p.exists() and hd_p.exists(), f"Missing ONNX/head: {ox_p} / {hd_p}"

    inf = Gen79AfterstateInference(onnx_path=ox_p, head_path=hd_p, prefer_trt=True)
    can_overlap = bool(rs.ort_can_overlap_leaf_rs())
    print(f"[Verify TRT FP16 G88/90 Tier A] Loaded {ox_p.name} ({inf.ort_info}) | can_overlap_leaf={can_overlap}", flush=True)
    assert can_overlap, "FATAL: ort_can_overlap_leaf_rs() returned False! Check ort_eval.rs model_fe>=60!"

    _ = rs.ort_benchmark_gpu([64, 128], 64, 20, "afterstate")
    b_res = json.loads(rs.ort_benchmark_gpu([1, 16, 64, 128], 64, 50, "afterstate"))["benchmarks"]
    by_b = {int(r["B"]): r for r in b_res}
    p50_64 = float(by_b[64]["p50_ms"])
    p50_128 = float(by_b[128]["p50_ms"])
    print(
        f"  [Latency N=64] B=1:{by_b[1]['p50_ms']:.3f}ms | B=16:{by_b[16]['p50_ms']:.3f}ms | "
        f"B=64 P50={p50_64:.3f}ms (Tier A <=6.5ms) | B=128 P50={p50_128:.3f}ms (Tier A <=12.0ms)",
        flush=True,
    )

    dev_p = DATA_DIR / "snapshots_dev_gen88.json"
    snaps = json.loads(dev_p.read_text("utf-8"))["snapshots"]
    max_v_anti = 0.0
    max_p3_2b = 0.0
    max_pto_2b = 0.0
    max_p3_1b = 0.0
    max_psum = 0.0
    aux_dim = 0
    seen_fams = set()
    checked = 0
    for _k, s in sorted(snaps.items()):
        fam = str(s.get("enemy_family", f"fam_{checked}"))
        if fam in seen_fams:
            continue
        seen_fams.add(fam)
        sym = json.loads(rs.ort_check_afterstate_dual_sym_gpu(json.dumps(s, separators=(",", ":"))))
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

    ok_lat = p50_64 <= 6.5 and p50_128 <= 12.0
    ok_sym = (aux_dim == 6) and (max_v_anti == 0.0) and (max_p3_2b < 1e-4) and (max_pto_2b < 1e-4) and (max_psum < 2e-3)
    print(
        f"=== [GEN 88 TIER A RUST TRT GATES] lat={ok_lat} | sym={ok_sym} (checked={checked}, aux_dim={aux_dim}, "
        f"max_v_anti={max_v_anti:.2e}, max_p3_2b={max_p3_2b:.2e}, max_p3_1b={max_p3_1b:.4f}) ===",
        flush=True,
    )
    assert ok_lat and ok_sym, "Gen 88 Tier A Rust TRT gate failed!"


def verify_parity_trt_g88(args) -> None:
    """Process 3/3: Pure Python ORT TRT FP16 Tier A parity check (`max_val_err <= 0.004`)."""
    from tools.headless_bb.ml.train_gen87 import verify_parity_trt_g87
    verify_parity_trt_g87(args)


def eval_only_g88(args) -> None:
    """Pure PyTorch single/dual/triple-val evaluation of a checkpoint (`--init-ckpt`) on `--val-zbin` (+ optional `--val-zbin-2`, `--val-zbin-3`)."""
    import torch
    from tools.headless_bb.ml.ranker_net import build_gen88_afterstate, unpack_afterstate_binary

    assert args.init_ckpt and args.val_zbin
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    ck = torch.load(pathlib.Path(args.init_ckpt), map_location=device, weights_only=False)
    cfg = ck.get("cfg", {})
    model = build_gen88_afterstate(
        dropout=0.0,
        n_layers=int(cfg.get("n_layers", 6)),
        use_dual_policy_head=bool(cfg.get("use_dual_policy_head", True)),
        use_moe_val_head=bool(cfg.get("use_moe_val_head", False)),
        f_ent=int(cfg.get("f_ent", 60)),
        f_cand=int(cfg.get("f_cand", 32)),
    ).to(device)
    model.load_state_dict(ck["state_dict"])
    model.eval()

    out = {"ckpt": str(args.init_ckpt)}
    for tag, zp in (("val1", args.val_zbin), ("val2", args.val_zbin_2), ("val3", args.val_zbin_3), ("val4", args.val_zbin_4)):
        if not zp or not pathlib.Path(zp).exists():
            continue
        p = pathlib.Path(zp)
        recs = unpack_afterstate_binary(zlib.decompress(p.read_bytes()))
        m = _evaluate_val_v5_g87(model, recs, device, microbatch=48)
        out[p.name] = m
        print(
            f"[EvalOnly {p.name}] n={len(recs)} | PairAUC={m['pair_auc_10']:.2f}% "
            f"(Open={m['pair_auc_open']:.2f}% Con={m['pair_auc_10_contested']:.2f}% "
            f"ConPwin={m['pair_auc_10_contested_pwin']:.2f}%[{m['n_contested_pwin_nodes']}n/{m['n_contested_pwin_pairs']}p] "
            f"SNR={m['pair_auc_snr']:.2f}% P={m['pale_auc_10']:.1f}% L={m['liv_auc_10']:.1f}% "
            f"B={m['beast_auc_10']:.1f}% M={m['mirror_auc_10']:.1f}%) | "
            f"ValPAUC={m['val_pair_auc_10']:.2f}%(pwin={m['val_pair_auc_10_contested_pwin']:.2f}%) | "
            f"Top1={m['top1_gain']:+.2f}/{m['oracle_gain']:+.2f} | "
            f"ValMAE={m['val_mae']:.4f} (1B={m['val_mae_1b']:.4f}, 1B2B={m['mae_1b_vs_2b']:.4f}) | "
            f"P3={m['p3_mae']:.4f} Sym3={m['sym3_1b_mae']:.4f}",
            flush=True,
        )
    if args.pt_ref_out:
        ref_out_p = pathlib.Path(args.pt_ref_out)
        ref_out_p.parent.mkdir(parents=True, exist_ok=True)
        ref_out_p.write_text(json.dumps(out, indent=2), encoding="utf-8")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--train-only", action="store_true")
    ap.add_argument("--soup-only", action="store_true")
    ap.add_argument("--eval-only", action="store_true")
    ap.add_argument("--export-step0-only", action="store_true")
    ap.add_argument("--dump-pt-ref", action="store_true")
    ap.add_argument("--verify-onnx-only", action="store_true")
    ap.add_argument("--verify-parity-only", action="store_true")

    ap.add_argument("--shard-dir", default="")
    ap.add_argument("--max-shards", type=int, default=0)
    ap.add_argument("--replay-dir", default="")
    ap.add_argument("--replay-shards", type=int, default=0)
    ap.add_argument("--val-zbin", default="")
    ap.add_argument("--val-zbin-2", default="", help="Optional secondary val zbin for anti-regression monitoring")
    ap.add_argument("--val-zbin-3", default=None, help="Optional tertiary val zbin for triple-val anti-regression monitoring")
    ap.add_argument("--val-zbin-4", default=None, help="Optional quaternary val zbin for Quad-Val anti-regression monitoring")
    ap.add_argument("--pt-ref-out", default="")

    ap.add_argument("--soup-ckpts", default="")
    ap.add_argument("--soup-weights", default="")
    ap.add_argument("--min-contested-auc", type=float, default=0.0, help="Optional floor on primary pair_auc_10_contested & pair_auc_10_contested_pwin for Model Soup selection")

    ap.add_argument("--n-layers", type=int, default=6)
    ap.add_argument("--dual-policy-head", action="store_true")
    ap.add_argument("--moe-val-head", action="store_true")
    ap.add_argument("--cold-start-head", action="store_true", help="Cold-start G88H from scratch (NEVER use in Gen 90)")
    ap.add_argument("--freeze-mid-frac", type=float, default=0.0, help="Fraction of steps to freeze middle Transformer layers")
    ap.add_argument("--freeze-all-blocks-frac", type=float, default=0.0, help="Fraction of steps to freeze all Transformer blocks.0..L-1 (Gen 90 EI-1 uses 0.15)")
    ap.add_argument("--prior-anchor-ckpt", default="", help="Optional frozen anchor checkpoint for Prior Entropy Anchor-KL")
    ap.add_argument("--prior-anchor-weight", type=float, default=0.0, help="Weight for KL(pi_theta0 || pi_theta) Prior Entropy Anchor regularization (Gen 90 uses 0.35)")
    ap.add_argument("--precontact-boost", type=float, default=0.45)

    ap.add_argument("--init-ckpt", default=str(DATA_DIR / "gen87_afterstate.pt"))
    ap.add_argument("--out-ckpt", default=str(DATA_DIR / "gen88_afterstate.pt"))
    ap.add_argument("--out-onnx", default=str(DATA_DIR / "gen88_afterstate.onnx"))
    ap.add_argument("--out-head", default=str(DATA_DIR / "gen88_afterstate_head.bin"))
    ap.add_argument("--epochs", type=int, default=6)
    ap.add_argument("--microbatch", type=int, default=64)
    ap.add_argument("--grad-accum", type=int, default=3)
    ap.add_argument("--lr", type=float, default=2.2e-4)
    ap.add_argument("--backbone-lr-mult", type=float, default=0.45)
    ap.add_argument("--val-weight", type=float, default=2.0)
    ap.add_argument("--val-rank-weight", type=float, default=0.0, help="Weight for explicit 1B value-head pairwise ranking loss (0.0 disables, Gen 89 uses 0.20)")
    ap.add_argument("--val-rank-beta", type=float, default=6.0, help="Margin sharpness beta for value-head pairwise ranking loss")
    ap.add_argument("--val-rank-delta", type=float, default=0.03, help="Normalized |q_i-q_j|/350.0 threshold for value-head pairwise ranking pairs")
    ap.add_argument("--val-rank-contested-mult", type=float, default=2.0, help="Extra pair weight when root 0.25 <= p_win_root <= 0.75")
    ap.add_argument("--aux-weight", type=float, default=1.6)
    ap.add_argument("--sym-mult", type=float, default=1.6)
    ap.add_argument("--z-blend", type=float, default=0.30)
    ap.add_argument("--dropout", type=float, default=0.06)
    ap.add_argument("--ep2-prune-ref-ckpt", default="", help="Optional reference ckpt for Ep02 pruning gate (exits 42 if pruned)")
    ap.add_argument("--seed", type=int, default=8801)
    args = ap.parse_args()

    modes = [
        args.train_only,
        args.soup_only,
        args.eval_only,
        args.export_step0_only,
        args.dump_pt_ref,
        args.verify_onnx_only,
        args.verify_parity_only,
    ]
    if sum(1 for m in modes if m) != 1:
        raise SystemExit("ERROR: Specify exactly ONE mode flag (strict single-GPU-process isolation!).")

    if args.train_only:
        train_and_export_g88(args)
    elif args.soup_only:
        run_soup_g88(args)
    elif args.eval_only:
        eval_only_g88(args)
    elif args.export_step0_only:
        export_step0_g90(args)
    elif args.dump_pt_ref:
        dump_pt_ref_g88(args)
    elif args.verify_onnx_only:
        verify_onnx_trt_g88(args)
    elif args.verify_parity_only:
        verify_parity_trt_g88(args)


if __name__ == "__main__":
    main()
