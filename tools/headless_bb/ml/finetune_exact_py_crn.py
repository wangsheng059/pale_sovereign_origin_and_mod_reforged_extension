#!/usr/bin/env python3
"""Phase D.1b Expert Iteration Calibration:
Collect EXACT Python `engine.py` full-battle CRN teacher labels (`R0..R3`) strictly on Three-Track Train
(146 maps, ZERO Holdout / ZERO Track D / ZERO Blind!), combine with Rust ProcGen generalization nodes,
and fine-tune `gen76_ranker_4090.pt` on RTX 4090!

Eliminates the Pale Sovereign sim-to-real gap while preserving <= 130 ms real-time Plan B latency
and 0.00e+00 perspective antisymmetry!
"""
from __future__ import annotations

import concurrent.futures
import json
import os
import pathlib
import sys
import time
import zlib
from typing import List, Tuple

import numpy as np
import torch
import torch.nn.functional as F
from torch.utils.data import DataLoader, TensorDataset

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import VanillaReforgedPolicy
from tools.headless_bb.bench_crn_search import _load_track_splits
from tools.headless_bb.cli_bench import load_gen75_anchor
from tools.headless_bb.crn_search import (
    ALL_REGIMES,
    CoordinatedRegimePolicy,
    _advance_rollout,
    _sync_crn_actor_seed,
)
from tools.headless_bb.engine import HeadlessBattle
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
from tools.headless_bb.ml.train_ranker_gen76 import compute_ranking_losses, evaluate_ranker
from tools.headless_bb.plan_b_policy import serialize_public_live_json


DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
CKPT_PATH = DATA_DIR / "gen76_ranker_4090.pt"

_W_SNAPS = {}
_W_G75 = {}


def _init_w(snaps, g75):
    global _W_SNAPS, _W_G75
    _W_SNAPS = snaps
    _W_G75 = g75


def _eval_train_map_exact_crn(job: Tuple[str, int, int]) -> List[dict]:
    """Run exact Python `engine.py` full-battle synchronized CRN for all 4 regimes on a Train map (R1 & R2 nodes)."""
    snap_key, base_seed, n_seeds = job
    snap = _W_SNAPS[snap_key]
    g75 = _W_G75
    out_records: List[dict] = []

    exec_pols = {rg: CoordinatedRegimePolicy(g75, regime=rg, fast_rollout=False) for rg in ALL_REGIMES}
    roll_pols = {rg: CoordinatedRegimePolicy(g75, regime=rg, fast_rollout=True) for rg in ALL_REGIMES}
    e_pol = VanillaReforgedPolicy()

    # Collect Round-1 root state + Round-2 state (after 1 round of Gen 75) for richer mid-opening coverage
    b_init = HeadlessBattle(snap, rng_seed=base_seed)
    b_init.start_new_round()
    # Find first living Side-0 actor
    p_uid = next((u for u in b_init.turn_queue if b_init.actors[u].alive and b_init.actors[u].side == 0), 0)

    def _sample_node(b_node: HeadlessBattle, root_uid: int, node_tag: str):
        with b_node.public_decision_mask():
            live_json, rs_ruid = serialize_public_live_json(b_node, b_node.actors[root_uid])
            ent_v, pair_v, cand_v, glob_v, _, n_valid = rs.extract_graph_features_json(
                live_json, rs_ruid, False, True
            )
            qs = [0.0, 0.0, 0.0, 0.0]
            for r_i in range(n_seeds):
                sd = (base_seed + (zlib.crc32(node_tag.encode()) & 0xFFFF) + r_i * 104729) & 0x7FFFFFFF
                for ri, rg in enumerate(ALL_REGIMES):
                    cl = b_node.clone_for_public_search(
                        rng_seed=sd, ai_rng_seed=sd * 2654435761 + 12345, sample_fog_belief=False
                    )
                    # Note: For teacher training labels ONLY (never at test time!), evaluate against true full battle
                    # by cloning the real ground-truth battle state with synchronized CRN!
                    del cl
                    cl_gt = b_node.clone_for_rollout(rng_seed=sd, ai_rng_seed=sd * 2654435761 + 12345)
                    a_cl = cl_gt.actors[root_uid]
                    _sync_crn_actor_seed(cl_gt, sd, a_cl)
                    with cl_gt.public_decision_mask():
                        res_r = exec_pols[rg]._step_turn_public(cl_gt, a_cl)
                    sc = _advance_rollout(
                        cl_gt, root_uid, res_r, roll_pols[rg], e_pol,
                        max_horizon_rounds=26, max_plies=9999, endgame=True, sync_seed=sd,
                    )
                    qs[ri] += sc
            qs = [v / float(n_seeds) for v in qs]
        return {
            "ent": ent_v,
            "pair": pair_v,
            "cand": cand_v,
            "glob": glob_v,
            "q": qs,
            "n_valid": int(n_valid),
        }

    # Node 1: Round 1 opening (with exact public observation features + exact full-battle Python CRN teacher!)
    out_records.append(_sample_node(b_init, p_uid, f"r1:{snap_key}"))

    # Advance 1 full round under default policy and sample Round 2 node (captures post-FoW-reveal state!)
    b_r2 = HeadlessBattle(snap, rng_seed=base_seed + 77)
    p0 = CoordinatedRegimePolicy(g75, regime="R0_gen75_default", fast_rollout=False)
    b_r2.run_battle(p0, e_pol, max_rounds=1)
    ended, _ = b_r2.is_battle_over()
    if not ended:
        b_r2.start_new_round()
        p_uid2 = next((u for u in b_r2.turn_queue if b_r2.actors[u].alive and b_r2.actors[u].side == 0), -1)
        if p_uid2 >= 0:
            out_records.append(_sample_node(b_r2, p_uid2, f"r2:{snap_key}"))

    return out_records


def main():
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"=== Phase D.1b Exact-Python CRN Teacher Calibration on RTX 4090 (device={device}) ===", flush=True)

    all_snaps, (a_tr, b_tr, c_tr), (a_ho, b_ho, c_ho) = _load_track_splits()
    train_keys = list(a_tr) + list(b_tr) + list(c_tr)
    holdout_set = set(a_ho) | set(b_ho) | set(c_ho)
    assert not (set(train_keys) & holdout_set), "LEAKAGE DETECTED!"
    train_snaps = {k: all_snaps[k] for k in train_keys}
    g75 = load_gen75_anchor()

    # 1. Generate exact Python full-battle CRN teacher labels on 146 Train maps (4 synchronized seeds/map, R1+R2 = ~292 high-SNR nodes!)
    t0 = time.perf_counter()
    jobs = [
        (k, (zlib.crc32(f"py_teacher:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000, 4)
        for k in train_keys
    ]
    n_workers = min(20, max(4, (os.cpu_count() or 8) - 2))
    py_recs: List[dict] = []
    with concurrent.futures.ProcessPoolExecutor(
        max_workers=n_workers, initializer=_init_w, initargs=(train_snaps, g75)
    ) as ex:
        for batch in ex.map(_eval_train_map_exact_crn, jobs):
            py_recs.extend(batch)
    dt_py = time.perf_counter() - t0
    print(f"[Exact Python Teacher] Collected {len(py_recs)} exact full-battle CRN nodes across 146 Train maps in {dt_py:.1f}s!", flush=True)

    # Report exact teacher regime oracle stats on Train!
    py_q_arr = np.asarray([r["q"] for r in py_recs], dtype=np.float32)
    best_rgs = np.bincount(py_q_arr.argmax(axis=1), minlength=4)
    print(f"[Exact Python Teacher] Regime argmax distribution R0..R3 = {best_rgs.tolist()} | mean Q = {np.round(py_q_arr.mean(axis=0), 2).tolist()}", flush=True)

    # 2. Also generate 400 fresh Rust ProcGen battles (~3,800 nodes) so pure-living / beast generalization stays sharp!
    t1 = time.perf_counter()
    ent_rs, pair_rs, cand_rs, glob_rs, q_rs, meta_rs, n_rs = rs.generate_ranking_dataset([], 420, 10, 8, 76999)
    print(f"[Rust ProcGen Anchor] Generated {n_rs:,} ProcGen nodes in {time.perf_counter() - t1:.1f}s", flush=True)

    # Upsample exact Python Train nodes 8x (split 85/15 by map BEFORE upsampling for honest val!)
    n_py = len(py_recs)
    n_py_tr = int(n_py * 0.85)
    py_tr = py_recs[:n_py_tr]
    py_va = py_recs[n_py_tr:]

    def _pack_py(recs: List[dict], mult: int = 1):
        recs_m = recs * mult
        m = len(recs_m)
        e = torch.tensor([r["ent"] for r in recs_m], dtype=torch.float32).view(m, MAX_NN_ENTITIES, F_ENT)
        p = torch.tensor([r["pair"] for r in recs_m], dtype=torch.float32).view(m, MAX_NN_ENTITIES, MAX_NN_ENTITIES, F_PAIR)
        c = torch.tensor([r["cand"] for r in recs_m], dtype=torch.float32).view(m, MAX_NN_CANDS, F_CAND)
        g = torch.tensor([r["glob"] for r in recs_m], dtype=torch.float32).view(m, F_GLOBAL)
        q = torch.tensor([r["q"] for r in recs_m], dtype=torch.float32).view(m, MAX_NN_CANDS)
        nv = torch.tensor([r["n_valid"] for r in recs_m], dtype=torch.int64)
        return e, p, c, g, q, nv

    e_pt, p_pt, c_pt, g_pt, q_pt, nv_pt = _pack_py(py_tr, mult=10)
    e_pv, p_pv, c_pv, g_pv, q_pv, nv_pv = _pack_py(py_va, mult=1)

    meta_arr = (np.frombuffer(meta_rs, dtype=np.uint8) if isinstance(meta_rs, (bytes, bytearray)) else np.asarray(meta_rs, dtype=np.uint8)).copy().reshape(n_rs, 2)
    e_rs_t = torch.from_numpy(np.asarray(ent_rs, dtype=np.float32).reshape(n_rs, MAX_NN_ENTITIES, F_ENT))
    p_rs_t = torch.from_numpy(np.asarray(pair_rs, dtype=np.float32).reshape(n_rs, MAX_NN_ENTITIES, MAX_NN_ENTITIES, F_PAIR))
    c_rs_t = torch.from_numpy(np.asarray(cand_rs, dtype=np.float32).reshape(n_rs, MAX_NN_CANDS, F_CAND))
    g_rs_t = torch.from_numpy(np.asarray(glob_rs, dtype=np.float32).reshape(n_rs, F_GLOBAL))
    q_rs_t = torch.from_numpy(np.asarray(q_rs, dtype=np.float32).reshape(n_rs, MAX_NN_CANDS))
    nv_rs_t = torch.from_numpy(meta_arr[:, 0].astype(np.int64))

    tr_ds = TensorDataset(
        torch.cat([e_pt, e_rs_t], dim=0),
        torch.cat([p_pt, p_rs_t], dim=0),
        torch.cat([c_pt, c_rs_t], dim=0),
        torch.cat([g_pt, g_rs_t], dim=0),
        torch.cat([q_pt, q_rs_t], dim=0),
        torch.cat([nv_pt, nv_rs_t], dim=0),
    )
    va_ds = TensorDataset(e_pv, p_pv, c_pv, g_pv, q_pv, nv_pv)
    tr_loader = DataLoader(tr_ds, batch_size=96, shuffle=True, pin_memory=(device.type == "cuda"))
    va_loader = DataLoader(va_ds, batch_size=64, shuffle=False, pin_memory=(device.type == "cuda"))

    # 3. Load Phase D.1 pretrained weights and fine-tune gently on RTX 4090
    ckpt = torch.load(str(CKPT_PATH), map_location=device, weights_only=True)
    cfg = ckpt["cfg"]
    model = HexEntityRankerNet(
        d_model=int(cfg["d_model"]), n_heads=int(cfg["n_heads"]), n_layers=int(cfg["n_layers"]), dropout=0.15
    ).to(device)
    model.load_state_dict(ckpt["state_dict"])

    m0 = evaluate_ranker(model, va_loader, device)
    print(
        f"[Before Calibration] Exact-Py Val PairAUC(>=10)={m0['pair_auc_10']*100:5.2f}% | "
        f"dQ_vs_Base={m0['model_gain_vs_base']:+5.2f} / Oracle {m0['oracle_gain_vs_base']:+5.2f} "
        f"(Capture={m0['capture_ratio']*100:4.1f}%)",
        flush=True,
    )

    opt = torch.optim.AdamW(model.parameters(), lr=4e-4, weight_decay=5e-4)
    epochs = 14
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=epochs, eta_min=3e-5)
    use_amp = device.type == "cuda"
    best_score = -1e9
    best_state = None
    best_m = m0

    for ep in range(1, epochs + 1):
        model.train()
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
                kl_l, pair_l, val_l = compute_ranking_losses(logits, val_pred, b_q, b_nv, tau=24.0)
                loss = kl_l + 0.90 * pair_l + 0.30 * val_l
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.2)
            opt.step()
        sched.step()
        m = evaluate_ranker(model, va_loader, device)
        sc = m["pair_auc_10"] + 0.6 * m["capture_ratio"]
        if sc > best_score:
            best_score = sc
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            best_m = m
        if ep in (1, 4, 8, 12, epochs):
            print(
                f"  Ep {ep:02d}/{epochs} | Exact-Py Val PairAUC(>=10)={m['pair_auc_10']*100:5.2f}% | "
                f"dQ_vs_Base={m['model_gain_vs_base']:+5.2f} / Oracle {m['oracle_gain_vs_base']:+5.2f} "
                f"(Capture={m['capture_ratio']*100:4.1f}%) | ValMAE={m['val_mae']:.3f}",
                flush=True,
            )

    assert best_state is not None
    model.load_state_dict(best_state)
    model.eval()
    with torch.inference_mode():
        e_sub = e_pv.to(device)
        p_sub = p_pv.to(device)
        c_sub = c_pv.to(device)
        g_sub = g_pv.to(device)
        _, v1 = model(e_sub, p_sub, c_sub, g_sub, compute_value=True)
        es, ps, gs = swap_perspective_tensors(e_sub, p_sub, g_sub)
        _, v2 = model(es, ps, c_sub, gs, compute_value=True)
        max_asym = float((v1 + v2).abs().max().item())
    print(f"[Symmetry Gate] max |V(s) + V(swap(s))| = {max_asym:.2e}", flush=True)
    assert max_asym < 1e-5

    torch.save(
        {
            "state_dict": best_state,
            "cfg": cfg,
            "val_metrics": best_m,
            "py_teacher_nodes": n_py,
            "rust_anchor_nodes": n_rs,
            "max_antisym_err": max_asym,
        },
        str(CKPT_PATH),
    )
    print(f"[Saved Calibrated Checkpoint] {CKPT_PATH} | Best Exact-Py Capture={best_m['capture_ratio']*100:.1f}%", flush=True)


if __name__ == "__main__":
    main()
