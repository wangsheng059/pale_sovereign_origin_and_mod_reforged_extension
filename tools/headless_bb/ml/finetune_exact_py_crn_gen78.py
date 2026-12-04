#!/usr/bin/env python3
"""Gen 78 Phase 3 Exact-Python CRN Teacher Calibration + Multi-Ecosystem Replay + Dynamic-N ONNX Export.

Collects EXACT Python `engine.py` full-battle CRN teacher labels strictly on Three-Track Train
(146 maps `s606..s1010`, ZERO Holdout / ZERO Track D / ZERO Blind!), covering R1/R2/R3 Macro
Regimes (`R0..R3`), mixes with balanced Multi-Ecosystem Rust Replay (Pure-Living + Beasts + Pale + Mirror
Atomic & Living/Beast Macro — excluding Pale Rust Macro bias!), fine-tunes `HexEntityRankerNet v3`
on RTX 4090, saves frozen `gen78_ranker_4090.pt`, and exports dynamic-N ONNX (`gen78_ranker_v3.onnx`
+ `gen78_value_v3.onnx`) with strict numerical parity & `0.0` antisymmetry verification!
"""
from __future__ import annotations

import argparse
import concurrent.futures
import os
import pathlib
import sys
import time
import zlib
from typing import Dict, List, Tuple

import numpy as np
import torch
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
    HexEntityRankerNet,
    export_v3_to_onnx,
    swap_perspective_tensors,
)
from tools.headless_bb.ml.train_ranker_gen78 import (
    SHARD_DIR,
    VALUE_SCALE,
    compute_ranking_losses_v3,
    evaluate_shards,
    load_shard_arrays,
    slice_batch_dynamic_n,
)
from tools.headless_bb.plan_b_policy import serialize_public_live_json

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
PY_CACHE_FILE = SHARD_DIR / "exact_py_train_g78_v3.npz"

_W_SNAPS: Dict[str, dict] = {}
_W_G75: Dict[str, float] = {}


def _init_w(snaps: Dict[str, dict], g75: Dict[str, float]):
    global _W_SNAPS, _W_G75
    _W_SNAPS = snaps
    _W_G75 = g75


def _eval_train_map_exact_crn(job: Tuple[str, int, int]) -> List[dict]:
    """Run exact Python `engine.py` full-battle synchronized CRN for R0..R3 across R1, R2, R3 on a Train map."""
    snap_key, base_seed, n_seeds = job
    snap = _W_SNAPS[snap_key]
    g75 = _W_G75
    out_records: List[dict] = []

    exec_pols = {rg: CoordinatedRegimePolicy(g75, regime=rg, fast_rollout=False) for rg in ALL_REGIMES}
    roll_pols = {rg: CoordinatedRegimePolicy(g75, regime=rg, fast_rollout=True) for rg in ALL_REGIMES}
    e_pol = VanillaReforgedPolicy()

    def _sample_macro_node(b_node: HeadlessBattle, root_uid: int, node_tag: str):
        with b_node.public_decision_mask():
            live_json, rs_ruid = serialize_public_live_json(b_node, b_node.actors[root_uid])
            eb, pb, cb, gb, _, n_valid = rs.extract_graph_features_bytes(live_json, rs_ruid, False, True)
            qs = [0.0] * MAX_NN_CANDS
            for r_i in range(n_seeds):
                sd = (base_seed + (zlib.crc32(node_tag.encode()) & 0xFFFF) + r_i * 104729) & 0x7FFFFFFF
                for ri, rg in enumerate(ALL_REGIMES):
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
            for ri in range(4):
                qs[ri] /= float(n_seeds)
        return {
            "ent": np.frombuffer(eb, dtype=np.float32).reshape(MAX_NN_ENTITIES, F_ENT).astype(np.float16),
            "pair": np.clip(np.round(np.frombuffer(pb, dtype=np.float32).reshape(MAX_NN_ENTITIES, MAX_NN_ENTITIES, F_PAIR) * 80.0), -127, 127).astype(np.int8),
            "cand": np.frombuffer(cb, dtype=np.float32).reshape(MAX_NN_CANDS, F_CAND).astype(np.float16),
            "glob": np.frombuffer(gb, dtype=np.float32).reshape(F_GLOBAL).astype(np.float16),
            "q": np.asarray(qs, dtype=np.float32),
            "n_valid": int(min(4, n_valid)),
            "is_macro": 1,
        }

    # Node 1: Round 1 opening
    b_r1 = HeadlessBattle(snap, rng_seed=base_seed)
    b_r1.start_new_round()
    p_uid1 = next((u for u in b_r1.turn_queue if b_r1.actors[u].alive and b_r1.actors[u].side == 0), 0)
    out_records.append(_sample_macro_node(b_r1, p_uid1, f"r1:{snap_key}"))

    # Node 2: Round 2 post-FoW-reveal
    b_r2 = HeadlessBattle(snap, rng_seed=base_seed + 77)
    p0 = CoordinatedRegimePolicy(g75, regime="R0_gen75_default", fast_rollout=False)
    b_r2.run_battle(p0, e_pol, max_rounds=1)
    if not b_r2.is_battle_over()[0]:
        b_r2.start_new_round()
        p_uid2 = next((u for u in b_r2.turn_queue if b_r2.actors[u].alive and b_r2.actors[u].side == 0), -1)
        if p_uid2 >= 0:
            out_records.append(_sample_macro_node(b_r2, p_uid2, f"r2:{snap_key}"))

    # Node 3: Round 3 mid-clash
    b_r3 = HeadlessBattle(snap, rng_seed=base_seed + 151)
    p0b = CoordinatedRegimePolicy(g75, regime="R0_gen75_default", fast_rollout=False)
    b_r3.run_battle(p0b, e_pol, max_rounds=2)
    if not b_r3.is_battle_over()[0]:
        b_r3.start_new_round()
        p_uid3 = next((u for u in b_r3.turn_queue if b_r3.actors[u].alive and b_r3.actors[u].side == 0), -1)
        if p_uid3 >= 0:
            out_records.append(_sample_macro_node(b_r3, p_uid3, f"r3:{snap_key}"))

    return out_records


@torch.inference_mode()
def eval_py_val(model: torch.nn.Module, loader: DataLoader, device: torch.device) -> Dict[str, float]:
    model.eval()
    tot_n = 0
    pair_c = 0.0
    pair_t = 0.0
    oracle_g = 0.0
    model_g = 0.0
    val_mae = 0.0
    for b_ent, b_pair, b_cand, b_glob, b_q, b_nv in loader:
        ent = b_ent.to(device, dtype=torch.float32)
        pair = b_pair.to(device, dtype=torch.float32) / 80.0
        cand = b_cand.to(device, dtype=torch.float32)
        glob = b_glob.to(device, dtype=torch.float32)
        q_crn = b_q.to(device, dtype=torch.float32)
        nv = b_nv.to(device, dtype=torch.int64)
        logits, vp = model(ent, pair, cand, glob, compute_value=True)
        B, K = logits.shape
        vm = torch.arange(K, device=device).unsqueeze(0) < nv.unsqueeze(1)
        ml = logits.masked_fill(~vm, -1e9)
        mq = q_crn.masked_fill(~vm, -1e9)
        pi = ml.argmax(dim=-1)
        pq = q_crn.gather(1, pi.unsqueeze(1)).squeeze(1)
        bq = mq.max(dim=-1).values
        base_q = q_crn[:, 0]
        mean_q = (q_crn * vm.to(q_crn.dtype)).sum(dim=-1) / nv.clamp(min=1).to(q_crn.dtype)
        tot_n += B
        oracle_g += float((bq - base_q).sum().item())
        model_g += float((pq - base_q).sum().item())
        val_mae += float((vp - torch.tanh(mean_q / VALUE_SCALE)).abs().sum().item())
        dq = q_crn.unsqueeze(2) - q_crn.unsqueeze(1)
        dl = logits.unsqueeze(2) - logits.unsqueeze(1)
        pm = vm.unsqueeze(2) & vm.unsqueeze(1) & (dq >= 10.0)
        pair_t += float(pm.sum().item())
        pair_c += float(((dl > 0) & pm).sum().item())
    return {
        "n": tot_n,
        "pair_auc_10": pair_c / max(1.0, pair_t),
        "model_gain_vs_base": model_g / max(1, tot_n),
        "oracle_gain_vs_base": oracle_g / max(1, tot_n),
        "capture_ratio": model_g / max(1e-6, oracle_g),
        "val_mae": val_mae / max(1, tot_n),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--init-ckpt", type=str, required=True)
    ap.add_argument("--out-ckpt", type=str, required=True)
    ap.add_argument("--py-seeds", type=int, default=6)
    ap.add_argument("--py-upsample", type=int, default=8)
    ap.add_argument("--rust-replay", type=int, default=60000)
    ap.add_argument("--epochs", type=int, default=6)
    ap.add_argument("--batch-size", type=int, default=256)
    ap.add_argument("--lr", type=float, default=4.0e-5)
    ap.add_argument("--seed", type=int, default=78901)
    ap.add_argument("--bf16", action="store_true")
    ap.add_argument("--export-onnx", action="store_true")
    ap.add_argument("--onnx-policy-out", type=str, default="")
    ap.add_argument("--onnx-value-out", type=str, default="")
    args = ap.parse_args()

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"=== Gen 78 v3 Exact-Python CRN Calibration + Multi-Ecosystem Replay (device={device}) ===", flush=True)

    # 1. Collect/load strict Train-only Exact-Python CRN teacher labels (146 maps s606..s1010, ZERO Holdout/TrackD/Blind!)
    if PY_CACHE_FILE.exists():
        dat = np.load(PY_CACHE_FILE)
        py_ent, py_pair, py_cand, py_glob, py_q, py_nv = (
            dat["ent"], dat["pair"], dat["cand"], dat["glob"], dat["q"], dat["nv"]
        )
        print(f"[Exact Python Teacher] Loaded cached {len(py_q)} strict Train nodes from {PY_CACHE_FILE.name}", flush=True)
    else:
        all_snaps, (a_tr, b_tr, c_tr), (a_ho, b_ho, c_ho) = _load_track_splits()
        train_keys = list(a_tr) + list(b_tr) + list(c_tr)
        holdout_set = set(a_ho) | set(b_ho) | set(c_ho)
        assert not (set(train_keys) & holdout_set), "LEAKAGE DETECTED!"
        train_snaps = {k: all_snaps[k] for k in train_keys}
        g75 = load_gen75_anchor()

        t0 = time.perf_counter()
        jobs = [
            (k, (zlib.crc32(f"py_g78:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000, args.py_seeds)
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
        py_ent = np.stack([r["ent"] for r in py_recs], axis=0)
        py_pair = np.stack([r["pair"] for r in py_recs], axis=0)
        py_cand = np.stack([r["cand"] for r in py_recs], axis=0)
        py_glob = np.stack([r["glob"] for r in py_recs], axis=0)
        py_q = np.stack([r["q"] for r in py_recs], axis=0)
        py_nv = np.asarray([r["n_valid"] for r in py_recs], dtype=np.int64)
        SHARD_DIR.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(PY_CACHE_FILE, ent=py_ent, pair=py_pair, cand=py_cand, glob=py_glob, q=py_q, nv=py_nv)
        print(f"[Exact Python Teacher] Collected & cached {len(py_q)} strict Train nodes (R1/R2/R3, seeds={args.py_seeds}) in {dt_py:.1f}s!", flush=True)

    best_rgs = np.bincount(py_q[:, :4].argmax(axis=1), minlength=4)
    print(f"[Exact Python Teacher] Regime argmax R0..R3={best_rgs.tolist()} | mean Q={np.round(py_q[:, :4].mean(axis=0), 2).tolist()}", flush=True)

    n_py = len(py_q)
    map_idx = np.arange(n_py) // 3
    va_mask = (map_idx % 7) == 6
    tr_mask = ~va_mask
    py_tr_idx = np.where(tr_mask)[0]
    py_va_idx = np.where(va_mask)[0]
    rng = np.random.default_rng(args.seed)

    # 2. Sample clean Multi-Ecosystem Rust Replay (ALL Atomic + Non-Pale Macro; zero Pale Rust Macro bias!)
    tr_shards = sorted(p for p in SHARD_DIR.glob("tr_iter*_s*") if (p / "q.npy").exists())
    newest_shards = [p for p in tr_shards if "tr_iter2_" in p.name] or tr_shards
    per_sh = max(256, args.rust_replay // max(1, len(newest_shards)))
    r_ent_l, r_pair_l, r_cand_l, r_glob_l, r_q_l, r_nv_l = [], [], [], [], [], []
    tot_atm_r, tot_lmac_r = 0, 0
    for sp in newest_shards:
        e_s, p_s, c_s, g_s, q_s, m_s = load_shard_arrays(sp)
        atm_idx = np.where(m_s[:, 1] == 0)[0]
        lmac_idx = np.where((m_s[:, 1] == 1) & (g_s[:, 13] < 0.1))[0]
        n_atm = min(len(atm_idx), int(per_sh * 0.65))
        n_lmac = min(len(lmac_idx), int(per_sh * 0.35))
        pick_a = rng.choice(atm_idx, size=n_atm, replace=False) if n_atm > 0 else np.array([], dtype=np.int64)
        pick_m = rng.choice(lmac_idx, size=n_lmac, replace=False) if n_lmac > 0 else np.array([], dtype=np.int64)
        idx = np.concatenate([pick_a, pick_m])
        tot_atm_r += len(pick_a); tot_lmac_r += len(pick_m)
        r_ent_l.append(e_s[idx]); r_pair_l.append(p_s[idx].copy()); r_cand_l.append(c_s[idx])
        r_glob_l.append(g_s[idx]); r_q_l.append(q_s[idx]); r_nv_l.append(m_s[idx, 0].astype(np.int64))
    rs_ent = np.concatenate(r_ent_l, axis=0)
    rs_pair = np.concatenate(r_pair_l, axis=0)
    rs_cand = np.concatenate(r_cand_l, axis=0)
    rs_glob = np.concatenate(r_glob_l, axis=0)
    rs_q = np.concatenate(r_q_l, axis=0)
    rs_nv = np.concatenate(r_nv_l, axis=0)
    print(f"[Multi-Ecosystem Replay] Sampled {len(rs_q):,} clean Rust nodes (Atomic={tot_atm_r:,}, LivingMacro={tot_lmac_r:,}, PaleRustMacro=0)", flush=True)

    # Balance Pale vs Pure-Living Exact-Python Train nodes 1:1 so Pale's R0 preference NEVER leaks into Pure-Living!
    u_pale = max(1, args.py_upsample)
    u_liv = max(1, int(round(u_pale * 2.2)))
    py_tr_pale = [i for i in py_tr_idx if float(py_glob[i, 13]) > 0.1 or (py_ent[i, :, 18] > 0.5).any()]
    py_tr_liv = [i for i in py_tr_idx if i not in set(py_tr_pale)]
    py_rep_idx = np.concatenate([
        np.repeat(np.asarray(py_tr_pale, dtype=np.int64), u_pale),
        np.repeat(np.asarray(py_tr_liv, dtype=np.int64), u_liv),
    ])
    tr_ent = np.concatenate([py_ent[py_rep_idx], rs_ent], axis=0)
    tr_pair = np.concatenate([py_pair[py_rep_idx], rs_pair], axis=0)
    tr_cand = np.concatenate([py_cand[py_rep_idx], rs_cand], axis=0)
    tr_glob = np.concatenate([py_glob[py_rep_idx], rs_glob], axis=0)
    tr_q = np.concatenate([py_q[py_rep_idx], rs_q], axis=0)
    tr_nv = np.concatenate([py_nv[py_rep_idx], rs_nv], axis=0)
    print(f"[Combined Balanced Calib Set] Total={len(tr_q):,} (PalePy={len(py_tr_pale)*u_pale:,} + LivPy={len(py_tr_liv)*u_liv:,} + Replay={len(rs_q):,}) | Stratified PyVal={len(py_va_idx)}", flush=True)

    va_loader = DataLoader(
        TensorDataset(
            torch.from_numpy(py_ent[py_va_idx]),
            torch.from_numpy(py_pair[py_va_idx]),
            torch.from_numpy(py_cand[py_va_idx]),
            torch.from_numpy(py_glob[py_va_idx]),
            torch.from_numpy(py_q[py_va_idx]),
            torch.from_numpy(py_nv[py_va_idx]),
        ),
        batch_size=64,
        shuffle=False,
    )

    ckpt = torch.load(args.init_ckpt, map_location=device, weights_only=True)
    cfg = dict(ckpt["cfg"])
    model = HexEntityRankerNet(
        d_model=int(cfg["d_model"]),
        n_heads=int(cfg["n_heads"]),
        n_layers=int(cfg["n_layers"]),
        dropout=0.10,
        f_ent=int(cfg["f_ent"]),
        f_cand=int(cfg["f_cand"]),
        f_global=int(cfg["f_global"]),
        use_v3_head=True,
    ).to(device)
    model.load_state_dict(ckpt["state_dict"])

    val_shards = sorted(p for p in SHARD_DIR.glob("val_*") if (p / "q.npy").exists())
    m_py0 = eval_py_val(model, va_loader, device)
    m_rs0 = evaluate_shards(model, val_shards, device, batch_size=512) if val_shards else {}
    print(
        f"[Before Calib] PyVal AUC={m_py0['pair_auc_10']*100:5.2f}% Cap={m_py0['capture_ratio']*100:4.1f}% | "
        f"RsVal All={m_rs0.get('pair_auc_10',0)*100:5.2f}% (Mac={m_rs0.get('macro_auc_10',0)*100:5.2f}% Atm={m_rs0.get('atomic_auc_10',0)*100:5.2f}%) ValCorr={m_rs0.get('val_corr',0):.3f}",
        flush=True,
    )

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=4e-4, betas=(0.9, 0.98))
    n_tot = len(tr_q)
    steps_per_ep = (n_tot + args.batch_size - 1) // args.batch_size
    sched = torch.optim.lr_scheduler.OneCycleLR(
        opt, max_lr=args.lr, total_steps=steps_per_ep * args.epochs + 4,
        pct_start=0.10, anneal_strategy="cos", div_factor=5.0, final_div_factor=20.0,
    )

    best_score = -1e9
    best_state = None
    best_py = m_py0
    best_rs = m_rs0

    for ep in range(1, args.epochs + 1):
        model.train()
        perm = rng.permutation(n_tot)
        for st in range(0, n_tot, args.batch_size):
            idx = perm[st : st + args.batch_size]
            if len(idx) < 8:
                continue
            e_sub, p_sub = slice_batch_dynamic_n(tr_ent, tr_pair, idx)
            ent = torch.from_numpy(e_sub).to(device, dtype=torch.float32, non_blocking=True)
            pair = torch.from_numpy(p_sub).to(device, dtype=torch.float32, non_blocking=True) / 80.0
            cand = torch.from_numpy(tr_cand[idx]).to(device, dtype=torch.float32, non_blocking=True)
            glob = torch.from_numpy(tr_glob[idx]).to(device, dtype=torch.float32, non_blocking=True)
            q_crn = torch.from_numpy(tr_q[idx]).to(device, dtype=torch.float32, non_blocking=True)
            nv = torch.from_numpy(tr_nv[idx]).to(device, non_blocking=True)
            opt.zero_grad(set_to_none=True)
            use_bf16 = bool(args.bf16 and device.type == "cuda")
            with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=use_bf16):
                logits, vp = model(ent, pair, cand, glob, compute_value=True)
                kl_l, pair_l, val_l = compute_ranking_losses_v3(logits.float(), vp.float(), q_crn, nv, tau=24.0)
                loss = kl_l + 1.00 * pair_l + 0.50 * val_l
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            sched.step()

        m_py = eval_py_val(model, va_loader, device)
        m_rs = evaluate_shards(model, val_shards, device, batch_size=512) if val_shards else {}
        joint_sc = (
            0.45 * (m_py["pair_auc_10"] + 0.4 * m_py["capture_ratio"])
            + 0.55 * (m_rs.get("pair_auc_10", 0.6) + 0.35 * m_rs.get("atomic_auc_10", 0.6) + 0.15 * m_rs.get("val_corr", 0.5))
        )
        if joint_sc > best_score:
            best_score = joint_sc
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            best_py = m_py
            best_rs = m_rs
        print(
            f"  Ep {ep:02d}/{args.epochs} | PyVal AUC={m_py['pair_auc_10']*100:5.2f}% Cap={m_py['capture_ratio']*100:4.1f}% | "
            f"RsVal All={m_rs.get('pair_auc_10',0)*100:5.2f}% (Mac={m_rs.get('macro_auc_10',0)*100:5.2f}% Atm={m_rs.get('atomic_auc_10',0)*100:5.2f}%) ValCorr={m_rs.get('val_corr',0):.3f}",
            flush=True,
        )

    assert best_state is not None
    model.load_state_dict(best_state)
    model.eval()

    with torch.inference_mode():
        e_sub = torch.from_numpy(py_ent[:64]).to(device, dtype=torch.float32)
        p_sub = torch.from_numpy(py_pair[:64]).to(device, dtype=torch.float32) / 80.0
        c_sub = torch.from_numpy(py_cand[:64]).to(device, dtype=torch.float32)
        g_sub = torch.from_numpy(py_glob[:64]).to(device, dtype=torch.float32)
        _, v1 = model(e_sub, p_sub, c_sub, g_sub, compute_value=True)
        es, ps, gs = swap_perspective_tensors(e_sub, p_sub, g_sub)
        _, v2 = model(es, ps, c_sub, gs, compute_value=True)
        max_asym = float((v1 + v2).abs().max().item())
    print(f"[Symmetry Gate] max |V(s) + V(swap(s))| = {max_asym:.2e} (threshold < 1e-5)", flush=True)
    assert max_asym < 1e-5

    cfg["calibrated_exact_py"] = True
    out_p = pathlib.Path(args.out_ckpt)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    torch.save(
        {
            "state_dict": best_state,
            "cfg": cfg,
            "val_metrics": best_rs,
            "py_val_metrics": best_py,
            "max_antisym_err": max_asym,
        },
        str(out_p),
    )
    print(f"[Saved Calibrated Gen 78 v3 Checkpoint] {out_p} ({out_p.stat().st_size/1024:.1f} KB)", flush=True)

    if args.export_onnx:
        p_ox = pathlib.Path(args.onnx_policy_out) if args.onnx_policy_out else (DATA_DIR / "gen78_ranker_v3.onnx")
        v_ox = pathlib.Path(args.onnx_value_out) if args.onnx_value_out else (DATA_DIR / "gen78_value_v3.onnx")
        ox_info = export_v3_to_onnx(model, p_ox, v_ox)
        print(f"[Exported Frozen Dynamic-N ONNX] {ox_info}", flush=True)
        assert ox_info["max_policy_err"] < 1e-4 and ox_info["max_value_err"] < 1e-4 and ox_info["max_antisym_err"] < 1e-5


if __name__ == "__main__":
    main()
