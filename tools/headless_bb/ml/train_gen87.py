#!/usr/bin/env python3
"""Gen 87 Stage 3 Trainer, Model Soup, ONNX Exporter & Isolated-Process TRT FP16 Hard-Gate Verifier (`train_gen87.py`).

Strict Single-GPU-Process Isolation (specify EXACTLY ONE mode flag per invocation):
  - `--train-only`: Pure PyTorch CUDA BF16 training supporting all 3 Stage 3 arms:
      * Baseline Single-Head (`G79I`)
      * Scheme 1 (`--dual-policy-head`): Dual-Head CPU Prior (`G87H`, combat + open readout blended by continuous `g_open`)
      * Scheme 1 + Scheme 2 (`--dual-policy-head --moe-val-head`): Soft-Gated MoE Value Head (swap-invariant 8-dim `phi_sym`) + `G87H`
  - `--soup-only`: Pure PyTorch CPU/CUDA Model Soup averaging multiple `.pt` checkpoints + unbiased CRN64 eval + ONNX/Head export.
  - `--dump-pt-ref`: Pure PyTorch CUDA pass dumping FP32 reference outputs on 32 `val_crn64_gen87.zbin` boards.
  - `--verify-onnx-only`: Pure Rust ORT TRT FP16 pass verifying `B=64 <= 4.5 ms`, `B=128 <= 8.8 ms`, & 5-eco `0.00e+00` antisymmetry.
  - `--verify-parity-only`: Pure Python ORT TRT FP16 pass verifying PyTorch FP32 vs TRT FP16 `max_val_err <= 0.004`.
"""
from __future__ import annotations

import argparse
import gc
import hashlib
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
HBB_DIR = pathlib.Path(__file__).resolve().parents[1]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))
if str(HBB_DIR) not in sys.path:
    sys.path.insert(0, str(HBB_DIR))

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"

VALUE_SCALE = 175.0
SOFTMAX_TAU = 13.0
PAIR_MIN_DQ = 6.0
PAIR_MIN_SNR_Z = 0.75
SE_FLOOR = 4.0
CONTESTED_Q_MAX = 245.0
EARLY_ROUND_GLOB_MAX = 7.5 / 15.0  # R1-R7 clash focus
LATE_ROUND_GLOB_MIN = 17.5 / 15.0  # R18-R32 endgame focus


def _sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest().upper()


def _map_md5_from_snap_or_live(obj: dict) -> str:
    if "map" in obj and isinstance(obj["map"], dict) and "tiles" in obj["map"]:
        m = obj["map"]
        w, h = int(m["width"]), int(m["height"])
        sparse = []
        for r in m["tiles"]:
            lvl, bad, blk, blos = int(r[2]), int(r[4]), int(r[5]), int(r[6])
            hide = int(r[8]) if len(r) >= 9 else 0
            if lvl != 0 or bad != 0 or blk != 0 or blos != 0 or hide != 0:
                sparse.append([int(r[0]), int(r[1]), lvl, bad, blk, blos, hide])
        sparse.sort()
    else:
        w = int(obj.get("w", obj.get("width", 28)))
        h = int(obj.get("h", obj.get("height", 24)))
        sparse = sorted(
            [
                [
                    int(r[0]),
                    int(r[1]),
                    int(r[2]),
                    int(r[3]) if len(r) > 3 else 0,
                    int(r[4]) if len(r) > 4 else 0,
                    int(r[5]) if len(r) > 5 else 0,
                    int(r[6]) if len(r) > 6 else 0,
                ]
                for r in obj.get("tiles", [])
                if len(r) >= 3
                and (
                    int(r[2]) != 0
                    or (len(r) > 3 and int(r[3]) != 0)
                    or (len(r) > 4 and int(r[4]) != 0)
                    or (len(r) > 5 and int(r[5]) != 0)
                    or (len(r) > 6 and int(r[6]) != 0)
                )
            ]
        )
    canon = json.dumps({"w": w, "h": h, "s": sparse}, separators=(",", ":"))
    return hashlib.md5(canon.encode("utf-8")).hexdigest()


def _load_protected_md5s() -> set:
    from tools.headless_bb.import_live_telemetry import ProtectedMapIndex

    pidx = ProtectedMapIndex.from_data_dir(DATA_DIR)
    md5s = set(pidx.exact_md5s)
    for fn in (
        "snapshots_dev_gen84.json",
        "snapshots_dev_gen85.json",
        "snapshots_dev_cross_origin_gen83.json",
        "snapshots_blind_cross_origin_gen83.json",
        "snapshots_blind_cross_origin_gen84.json",
        "snapshots_blind_cross_origin_gen85.json",
    ):
        p = DATA_DIR / fn
        if p.exists():
            raw = json.loads(p.read_text("utf-8"))
            snaps = raw.get("snapshots", raw)
            if isinstance(snaps, dict):
                for s in snaps.values():
                    if isinstance(s, dict):
                        md5s.add(_map_md5_from_snap_or_live(s))
    return md5s


def _summarize_shard_v5(recs: List[Dict[str, object]]) -> str:
    n = max(1, len(recs))
    eco = [0, 0, 0, 0]
    k_sum = 0
    r_early = 0
    r_late = 0
    pwin_sum = 0.0
    pto_sum = 0.0
    ploss_sum = 0.0
    for r in recs:
        e = int(r["eco_id"])
        if 0 <= e < 4:
            eco[e] += 1
        k_sum += int(r["k"])
        rg = float(r["states"][0][4][0])
        if rg <= EARLY_ROUND_GLOB_MAX:
            r_early += 1
        if rg >= LATE_ROUND_GLOB_MIN:
            r_late += 1
        pa = r.get("pve_aux")
        if pa is not None and pa.shape[0] > 0:
            pwin_sum += float(pa[0, 0])
            pto_sum += float(pa[0, 1])
            ploss_sum += float(pa[0, 2])
    return (
        f"avgK={k_sum/n:.1f} eco[P={100*eco[0]/n:.1f}% L={100*eco[1]/n:.1f}% B={100*eco[2]/n:.1f}% M={100*eco[3]/n:.1f}%] "
        f"R1-7={100*r_early/n:.1f}% R18+={100*r_late/n:.1f}% P(W/T/L)=({pwin_sum/n:.2f}/{pto_sum/n:.2f}/{ploss_sum/n:.2f})"
    )


def _collate_microbatch_v5(recs: List[Dict[str, object]], device) -> Dict[str, object]:
    import torch
    from tools.headless_bb.ml.ranker_net import F_CAND, F_ENT, F_GLOBAL, reconstruct_pair_from_compact

    flat_states = []
    post_indices: List[int] = []
    cand_list: List[np.ndarray] = []
    q_list: List[np.ndarray] = []
    q_sym_list: List[np.ndarray] = []
    pi_list: List[np.ndarray] = []
    se_list: List[np.ndarray] = []
    aux_risk_list: List[np.ndarray] = []
    pve_aux_list: List[np.ndarray] = []
    v_root_list: List[float] = []
    z_sym_list: List[float] = []
    z_out_list: List[int] = []
    z_aloss_list: List[float] = []
    z_eclr_list: List[float] = []
    z_post_list: List[np.ndarray] = []
    k_list: List[int] = []
    eco_list: List[int] = []
    pre_pve_aux_list: List[np.ndarray] = []
    pre_coll_list: List[float] = []

    for r in recs:
        k = int(r["k"])
        st_list = r["states"]
        pre_idx = len(flat_states)
        flat_states.extend(st_list)
        post_indices.extend(range(pre_idx + 1, pre_idx + 1 + k))
        cand_list.append(r["cand"])
        qv = np.asarray(r["q"], dtype=np.float32)
        qsv = np.asarray(r.get("q_sym", qv), dtype=np.float32)
        q_list.append(qv)
        q_sym_list.append(qsv)

        pv = r.get("pi")
        if pv is not None and len(pv) == k and float(np.sum(pv)) > 0.5:
            pi_arr = np.clip(np.asarray(pv, dtype=np.float32), 0.0, 1.0)
            pi_arr = pi_arr / max(1e-9, float(pi_arr.sum()))
        else:
            ex = np.exp(np.clip((qv - float(np.max(qv))) / SOFTMAX_TAU, -20.0, 0.0))
            pi_arr = (ex / max(1e-9, float(ex.sum()))).astype(np.float32)
        pi_list.append(pi_arr)

        se_arr = r.get("se")
        se_list.append(np.asarray(se_arr, dtype=np.float32) if se_arr is not None else np.zeros(k, dtype=np.float32))
        ar = np.asarray(r["aux"], dtype=np.float32)
        aux_risk_list.append(ar)

        pa = r.get("pve_aux")
        if pa is not None and pa.shape == (k, 5):
            pa_f = np.asarray(pa, dtype=np.float32)
        else:
            pa_f = np.zeros((k, 5), dtype=np.float32)
            pa_f[:, 0] = (qsv >= 130.0).astype(np.float32)
            pa_f[:, 2] = (qsv <= -130.0).astype(np.float32)
            pa_f[:, 1] = 1.0 - pa_f[:, 0] - pa_f[:, 2]
        pve_aux_list.append(pa_f)
        pre_pve_aux_list.append((pi_arr[:, None] * pa_f).sum(axis=0))
        pre_coll_list.append(float(np.dot(pi_arr, ar[:, 1])))

        vr = float(r.get("v_root", float(np.dot(pi_arr, qsv))))
        zs = float(r.get("z_sym", vr))
        v_root_list.append(vr)
        z_sym_list.append(zs)
        z_out_list.append(int(r.get("z_outcome", 0 if zs >= 130.0 else (2 if zs <= -130.0 else 1))))
        z_aloss_list.append(float(r.get("z_ally_loss", float(pre_pve_aux_list[-1][3]))))
        z_eclr_list.append(float(r.get("z_enemy_clr", float(pre_pve_aux_list[-1][4]))))
        z_post_list.append(np.full((k,), zs, dtype=np.float32))
        k_list.append(k)
        eco_list.append(int(r["eco_id"]))

    B_st = len(flat_states)
    n_max = max(1, min(64, max(st[0] for st in flat_states)))
    ent_np = np.zeros((B_st, n_max, F_ENT), dtype=np.float16)
    geom_np = np.zeros((B_st, n_max, 6), dtype=np.int8)
    los_np = np.zeros((B_st, n_max), dtype=np.uint64)
    glob_np = np.zeros((B_st, F_GLOBAL), dtype=np.float16)
    vm_np = np.zeros((B_st, n_max), dtype=np.float32)
    for bi, (ne, e_a, g_a, l_a, gl_a) in enumerate(flat_states):
        ni = min(ne, n_max)
        ef = min(F_ENT, int(e_a.shape[1]))
        ent_np[bi, :ni, :ef] = e_a[:ni, :ef]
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
    q_sym_pad = np.zeros((B_nd, K_max), dtype=np.float32)
    se_pad = np.zeros((B_nd, K_max), dtype=np.float32)
    pi_pad = np.zeros((B_nd, K_max), dtype=np.float32)
    k_mask = np.zeros((B_nd, K_max), dtype=np.bool_)
    cand_pad = np.zeros((B_nd, K_max, F_CAND), dtype=np.float16)
    pre_node_idx = np.zeros((B_nd,), dtype=np.int64)
    post_node_idx = np.zeros((B_nd, K_max), dtype=np.int64)
    post_eco_list: List[int] = []
    off = 0
    for ni_idx in range(B_nd):
        ki = k_list[ni_idx]
        pre_node_idx[ni_idx] = off
        post_node_idx[ni_idx, :ki] = np.arange(off + 1, off + 1 + ki, dtype=np.int64)
        post_node_idx[ni_idx, ki:] = off + 1
        off += 1 + ki
        q_pad[ni_idx, :ki] = q_list[ni_idx]
        q_sym_pad[ni_idx, :ki] = q_sym_list[ni_idx]
        se_pad[ni_idx, :ki] = np.nan_to_num(se_list[ni_idx][:ki], nan=0.0, posinf=50.0, neginf=0.0)
        pi_pad[ni_idx, :ki] = pi_list[ni_idx]
        c_arr = cand_list[ni_idx]
        cf = min(F_CAND, int(c_arr.shape[1]))
        cand_pad[ni_idx, :ki, :cf] = c_arr[:ki, :cf]
        k_mask[ni_idx, :ki] = True
        post_eco_list.extend([eco_list[ni_idx]] * ki)

    aux6_post = np.concatenate(
        [np.concatenate([pa, ar[:, 1:2]], axis=-1) for pa, ar in zip(pve_aux_list, aux_risk_list)],
        axis=0,
    )
    aux6_pre = np.stack(
        [np.concatenate([pa, np.array([cl], dtype=np.float32)]) for pa, cl in zip(pre_pve_aux_list, pre_coll_list)],
        axis=0,
    )

    return {
        "ent": ent_t,
        "pair": pair_t,
        "glob": glob_t,
        "pre_node_idx": torch.from_numpy(pre_node_idx).to(device, non_blocking=True),
        "post_node_idx": torch.from_numpy(post_node_idx).to(device, non_blocking=True),
        "post_idx": torch.tensor(post_indices, dtype=torch.int64, device=device),
        "cand_pad": torch.from_numpy(cand_pad).to(device, dtype=torch.float32, non_blocking=True),
        "q_pad": torch.from_numpy(q_pad).to(device, non_blocking=True),
        "q_sym_pad": torch.from_numpy(q_sym_pad).to(device, non_blocking=True),
        "q_sym_flat": torch.from_numpy(np.concatenate(q_sym_list, axis=0)).to(device, non_blocking=True),
        "z_post_flat": torch.from_numpy(np.concatenate(z_post_list, axis=0)).to(device, non_blocking=True),
        "se_pad": torch.from_numpy(se_pad).to(device, non_blocking=True),
        "pi_pad": torch.from_numpy(pi_pad).to(device, non_blocking=True),
        "aux6_pre": torch.from_numpy(aux6_pre).to(device, non_blocking=True),
        "aux6_post": torch.from_numpy(aux6_post).to(device, non_blocking=True),
        "v_root": torch.tensor(v_root_list, dtype=torch.float32, device=device),
        "z_sym": torch.tensor(z_sym_list, dtype=torch.float32, device=device),
        "z_outcome": torch.tensor(z_out_list, dtype=torch.int64, device=device),
        "z_ally_loss": torch.tensor(z_aloss_list, dtype=torch.float32, device=device),
        "z_enemy_clr": torch.tensor(z_eclr_list, dtype=torch.float32, device=device),
        "k_mask": torch.from_numpy(k_mask).to(device, non_blocking=True),
        "eco": torch.tensor(eco_list, dtype=torch.int64, device=device),
        "post_eco": torch.tensor(post_eco_list, dtype=torch.int64, device=device),
    }


def _bucketed_indices(recs: List[Dict[str, object]], microbatch: int, rng: np.random.Generator) -> List[List[int]]:
    keys = []
    for idx, r in enumerate(recs):
        n_ent = int(r["states"][0][0])
        k_v = int(r["k"])
        keys.append(((n_ent + 7) // 8, (k_v + 3) // 4, float(rng.random()), idx))
    keys.sort()
    ordered = [x[3] for x in keys]
    batches = [ordered[i : i + microbatch] for i in range(0, len(ordered), microbatch) if len(ordered[i : i + microbatch]) >= 8]
    rng.shuffle(batches)
    return batches


def _compute_losses_gen87(
    model,
    batch: Dict[str, object],
    use_bf16: bool = True,
    val_weight: float = 2.0,
    aux_weight: float = 1.6,
    sym_mult: float = 1.6,
    z_blend: float = 0.30,
    precontact_boost: float = 0.45,
    val_rank_weight: float = 0.0,
    val_rank_beta: float = 6.0,
    val_rank_delta: float = 0.03,
    val_rank_contested_mult: float = 2.0,
    anchor_model=None,
    prior_anchor_weight: float = 0.0,
):
    """Gen 87 Joint Loss supporting Single-Head (`G79I`), Scheme 1 (`G87H`), and Scheme 1+2 (`MoE Value + G87H`)."""
    import torch
    import torch.nn.functional as F
    from tools.headless_bb.ml.ranker_net import compute_g_open_torch, swap_perspective_tensors

    with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=use_bf16):
        pre_n = batch["pre_node_idx"]
        post_n = batch["post_node_idx"]
        post_idx = batch["post_idx"]
        k_mask = batch["k_mask"]

        ent_c = batch["ent"].clamp(-3.0, 3.0)
        glob_c = batch["glob"].clamp(-3.0, 3.0)
        ent_clean = torch.cat([torch.zeros_like(ent_c[..., :1]), ent_c[..., 1:]], dim=-1)
        glob_clean = torch.cat([glob_c[..., :13], torch.zeros_like(glob_c[..., 13:14]), glob_c[..., 14:]], dim=-1)

        post_sub = post_idx[::3]
        swap_idx = torch.cat([pre_n, post_sub], dim=0)
        ent_s, pair_s, glob_s = swap_perspective_tensors(ent_clean[swap_idx], batch["pair"][swap_idx], glob_clean[swap_idx])

        B_main = ent_clean.size(0)
        ent_cat = torch.cat([ent_clean, ent_s], dim=0)
        pair_cat = torch.cat([batch["pair"], pair_s], dim=0)
        glob_cat = torch.cat([glob_clean, glob_s], dim=0)
        h_cat = model._encode_clean_board(ent_cat, pair_cat, glob_cat)
        v_cat = model._eval_val_raw(h_cat, ent_cat, glob_cat)
        ax_cat = model.aux_head(h_cat)

        h_all = h_cat[:B_main]
        v_pos_raw = v_cat[:B_main]
        v_neg_sub = v_cat[B_main:]
        v_pos_sub = v_pos_raw[swap_idx]
        v_anti_sub = torch.tanh(0.5 * (v_pos_sub - v_neg_sub))
        n_pre = pre_n.size(0)
        v_anti_pre = v_anti_sub[:n_pre]
        v_anti_post_sub = v_anti_sub[n_pre:]
        v_1b_all = torch.tanh(v_pos_raw)

        ax_pos_raw = ax_cat[:B_main]
        ax_neg_sub = ax_cat[B_main:]
        ax_pos_sub = ax_pos_raw[swap_idx]
        sym_l_w = 0.5 * (ax_pos_sub[:, 0] + ax_neg_sub[:, 2])
        sym_l_t = 0.5 * (ax_pos_sub[:, 1] + ax_neg_sub[:, 1])
        sym_l_l = 0.5 * (ax_pos_sub[:, 2] + ax_neg_sub[:, 0])
        sym_logits_3_sub = torch.stack([sym_l_w, sym_l_t, sym_l_l], dim=-1)
        aux_prob_all = torch.cat([torch.softmax(ax_pos_raw[:, :3], dim=-1), torch.sigmoid(ax_pos_raw[:, 3:])], dim=-1)

        g_open = compute_g_open_torch(batch["ent"][pre_n], batch["glob"][pre_n])
        logits_raw = model.score_candidates_set(
            h_all[pre_n].unsqueeze(1),
            h_all[post_n],
            batch["cand_pad"],
            v_1b_all[pre_n].unsqueeze(1),
            v_1b_all[post_n],
            aux_prob_all[post_n],
            k_mask,
            g_open=g_open,
        )

    logits_pad = logits_raw.float().masked_fill(~k_mask, -1e4)
    v_pre_2b_f = v_anti_pre.float()
    v_post_sub_2b_f = v_anti_post_sub.float()
    v_1b_f = v_1b_all.float()
    v_sym_pen = ((v_pos_sub.float() + v_neg_sub.float()) ** 2).mean()

    q_pad = batch["q_pad"].float()
    q_sym_pad = batch["q_sym_pad"].float()
    q_sym_flat = batch["q_sym_flat"].float()
    z_post_flat = batch["z_post_flat"].float()
    se_pad = batch["se_pad"].float().clamp(min=0.0, max=60.0)
    eco_t = batch["eco"]
    post_eco_t = batch["post_eco"]

    q0_sym = q_sym_pad[:, 0]
    q_masked_hi = torch.where(k_mask, q_pad, torch.full_like(q_pad, -1e9))
    q_masked_lo = torch.where(k_mask, q_pad, torch.full_like(q_pad, 1e9))
    q_spread = (q_masked_hi.max(dim=-1).values - q_masked_lo.min(dim=-1).values).clamp(min=0.0)
    is_contested = q0_sym.abs() <= 190.0
    is_clutch = (~is_contested) & (q0_sym.abs() <= 330.0) & (q_spread >= 8.0)
    is_blowout_swing = (~is_contested) & (~is_clutch) & (q_spread >= 14.0)
    tier_w = torch.where(is_contested, 1.0, torch.where(is_clutch, 0.78, torch.where(is_blowout_swing, 0.32, 0.0)))
    pre_round_norm = batch["glob"][pre_n, 0].float()
    is_key_phase = (pre_round_norm <= EARLY_ROUND_GLOB_MAX) | (pre_round_norm >= LATE_ROUND_GLOB_MIN)
    round_w = torch.where(is_key_phase, 1.35, 1.0)
    # Gen 87 Pillar 3: smooth continuous pre-contact emphasis on R1-R5 positioning/formation frames
    phase_w = 1.0 + float(precontact_boost) * g_open.float()
    pol_w = round_w * tier_w * phase_w

    log_p = F.log_softmax(logits_pad, dim=-1)
    pi_tgt = batch["pi_pad"].float()
    kl_per_node = -(pi_tgt * log_p.clamp(min=-20.0)).sum(dim=-1)

    K_max = q_pad.size(1)
    dq = q_pad.unsqueeze(2) - q_pad.unsqueeze(1)
    dl = logits_pad.unsqueeze(2) - logits_pad.unsqueeze(1)
    se_i = se_pad.unsqueeze(2)
    se_j = se_pad.unsqueeze(1)
    idx_k = torch.arange(K_max, device=q_pad.device)
    is_i0 = (idx_k == 0).view(1, K_max, 1)
    is_j0 = (idx_k == 0).view(1, 1, K_max)
    se_pair = torch.where(is_i0, se_j, torch.where(is_j0, se_i, 0.5 * (se_i + se_j))).clamp(min=SE_FLOOR)
    z_snr = dq / se_pair

    best_k = q_masked_hi.argmax(dim=-1)
    is_i_best = idx_k.view(1, K_max, 1) == best_k.view(-1, 1, 1)
    is_j_best = idx_k.view(1, 1, K_max) == best_k.view(-1, 1, 1)
    q_no_best = q_masked_hi.masked_fill(idx_k.view(1, K_max) == best_k.view(-1, 1), -1e9)
    second_k = q_no_best.argmax(dim=-1)
    is_top2_pair = (is_i_best & (idx_k.view(1, 1, K_max) == second_k.view(-1, 1, 1))) | (
        is_j_best & (idx_k.view(1, K_max, 1) == second_k.view(-1, 1, 1))
    )
    focal_w = torch.where(is_top2_pair, 3.25, torch.where(is_i_best | is_j_best | is_i0 | is_j0, 2.35, 0.65))
    pol_active = is_contested | is_clutch | is_blowout_swing
    pair_valid = (
        k_mask.unsqueeze(2) & k_mask.unsqueeze(1) & (dq >= PAIR_MIN_DQ) & (z_snr >= PAIR_MIN_SNR_Z) & pol_active.view(-1, 1, 1)
    )
    node_scale = (q_spread / 2.5).clamp(min=8.0, max=24.0).view(-1, 1, 1)
    w_pair_all = pol_w.view(-1, 1, 1) * focal_w * torch.sigmoid((z_snr - 0.85) * 1.85) * torch.log1p((dq - 2.0).clamp(min=0.0) / node_scale)
    pair_loss_mat = F.softplus(0.65 - dl)

    zb = float(z_blend)
    v_root_t = batch["v_root"].float()
    z_sym_t = batch["z_sym"].float()
    q_ex = torch.softmax(torch.where(k_mask, q_pad / SOFTMAX_TAU, torch.full_like(q_pad, -1e4)), dim=-1)
    q_sym_soft = (q_ex * q_sym_pad).sum(dim=-1)
    v_sym_unbiased = 0.35 * q0_sym + 0.45 * q_sym_soft + 0.20 * v_root_t
    v_tgt_pre = (1.0 - zb) * torch.tanh(v_sym_unbiased / VALUE_SCALE) + zb * torch.tanh(z_sym_t / VALUE_SCALE)
    v_tgt_post = (1.0 - 0.35 * zb) * torch.tanh(q_sym_flat / VALUE_SCALE) + (0.35 * zb) * torch.tanh(z_post_flat / VALUE_SCALE)

    huber_2b_pre = F.smooth_l1_loss(v_pre_2b_f, v_tgt_pre, beta=0.08, reduction="none")
    huber_2b_post_sub = F.smooth_l1_loss(v_post_sub_2b_f, v_tgt_post[::3], beta=0.08, reduction="none")
    huber_1b_pre = F.smooth_l1_loss(v_1b_f[pre_n], v_tgt_pre, beta=0.08, reduction="none")
    huber_1b_post = F.smooth_l1_loss(v_1b_f[post_idx], v_tgt_post, beta=0.08, reduction="none")
    post_eco_sub = post_eco_t[::3]

    kl_eco_losses, kl_eco_w = [], []
    pr_eco_losses, pr_eco_w = [], []
    v2_eco_losses, v1_eco_losses, v_eco_w = [], [], []
    for eid in (0, 1, 2, 3):
        em = eco_t == eid
        if not em.any():
            continue
        pw_e = pol_w * em.float()
        if float(pw_e.sum().item()) > 0.5:
            kl_eco_losses.append((kl_per_node * pw_e).sum() / pw_e.sum().clamp(min=1e-6))
            kl_eco_w.append(min(1.0, int((pw_e > 0.0).sum().item()) / 4.0))
        pv_e = pair_valid & em.view(-1, 1, 1)
        if pv_e.any():
            wp_e = w_pair_all[pv_e]
            if float(wp_e.sum().item()) > 1e-4:
                pr_eco_losses.append((wp_e * pair_loss_mat[pv_e]).sum() / wp_e.sum().clamp(min=1e-6))
                pr_eco_w.append(min(1.0, int(pv_e.any(dim=(1, 2)).sum().item()) / 4.0))
        em_post = post_eco_t == eid
        em_sub = post_eco_sub == eid
        l2_pre = huber_2b_pre[em].mean()
        l1_pre = huber_1b_pre[em].mean()
        l2_post = huber_2b_post_sub[em_sub].mean() if em_sub.any() else l2_pre
        l1_post = huber_1b_post[em_post].mean() if em_post.any() else l1_pre
        v2_eco_losses.append(0.70 * l2_pre + 0.30 * l2_post)
        v1_eco_losses.append(0.70 * l1_pre + 0.30 * l1_post)
        v_eco_w.append(min(1.0, int(em.sum().item()) / 4.0))

    loss_kl = sum(w * l for w, l in zip(kl_eco_w, kl_eco_losses)) / max(1e-6, sum(kl_eco_w)) if kl_eco_losses else logits_raw.sum() * 0.0
    loss_pair = sum(w * l for w, l in zip(pr_eco_w, pr_eco_losses)) / max(1e-6, sum(pr_eco_w)) if pr_eco_losses else logits_raw.sum() * 0.0
    vw_tot = max(1e-6, sum(v_eco_w))
    loss_val_2b = sum(w * l for w, l in zip(v_eco_w, v2_eco_losses)) / vw_tot if v2_eco_losses else huber_2b_pre.mean()
    loss_val_1b = sum(w * l for w, l in zip(v_eco_w, v1_eco_losses)) / vw_tot if v1_eco_losses else huber_1b_pre.mean()

    v_sub_2b_all = torch.cat([v_pre_2b_f, v_post_sub_2b_f], dim=0)
    loss_1b2b = F.smooth_l1_loss(v_1b_f[swap_idx], v_sub_2b_all.detach(), beta=0.025)
    loss_val = loss_val_2b + 0.90 * loss_val_1b + (1.10 * float(sym_mult)) * loss_1b2b + (0.65 * float(sym_mult)) * v_sym_pen

    aux6_pre_t = batch["aux6_pre"].float().clamp(0.0, 1.0)
    aux6_post_t = batch["aux6_post"].float().clamp(0.0, 1.0)
    z_out_oh = F.one_hot(batch["z_outcome"].clamp(0, 2), num_classes=3).float()
    tgt_3way_pre = (1.0 - zb) * aux6_pre_t[:, :3] + zb * z_out_oh
    tgt_3way_pre = tgt_3way_pre / tgt_3way_pre.sum(dim=-1, keepdim=True).clamp(min=1e-6)
    tgt_3way_post = aux6_post_t[:, :3]
    tgt_3way_post = tgt_3way_post / tgt_3way_post.sum(dim=-1, keepdim=True).clamp(min=1e-6)
    tgt_3way_sub = torch.cat([tgt_3way_pre, tgt_3way_post[::3]], dim=0)

    l3_pos_pre = ax_pos_raw[pre_n, :3].float()
    l3_pos_post = ax_pos_raw[post_idx, :3].float()
    l3_sym_sub = sym_logits_3_sub.float()

    ce_3way_2b = -(tgt_3way_sub * F.log_softmax(l3_sym_sub, dim=-1)).sum(dim=-1).mean()
    ce_3way_1b = 0.60 * (-(tgt_3way_pre * F.log_softmax(l3_pos_pre, dim=-1)).sum(dim=-1).mean()) + 0.40 * (
        -(tgt_3way_post * F.log_softmax(l3_pos_post, dim=-1)).sum(dim=-1).mean()
    )
    ax_p_s = ax_pos_sub[:, :3].float()
    ax_n_s = ax_neg_sub[:, :3].float()
    ax_p_c = ax_p_s - ax_p_s.mean(dim=-1, keepdim=True)
    ax_n_c = ax_n_s - ax_n_s.mean(dim=-1, keepdim=True)
    ax_n_flip = torch.stack([ax_n_c[:, 2], ax_n_c[:, 1], ax_n_c[:, 0]], dim=-1)
    sym3_logit_pen = ((ax_p_c - ax_n_flip) ** 2).mean()
    p1b_3_sub = torch.softmax(ax_p_s, dim=-1)
    p2b_3_sub = torch.softmax(l3_sym_sub, dim=-1)
    sym3_prob_pen = F.smooth_l1_loss(p1b_3_sub, p2b_3_sub.detach(), beta=0.02)

    tgt_frac_pre = torch.stack(
        [
            (1.0 - 0.35 * zb) * aux6_pre_t[:, 3] + 0.35 * zb * batch["z_ally_loss"].float(),
            (1.0 - 0.35 * zb) * aux6_pre_t[:, 4] + 0.35 * zb * batch["z_enemy_clr"].float(),
            aux6_pre_t[:, 5],
        ],
        dim=-1,
    ).clamp(0.0, 1.0)
    tgt_frac_post = aux6_post_t[:, 3:6].clamp(0.0, 1.0)
    bce_frac_pre = F.binary_cross_entropy_with_logits(ax_pos_raw[pre_n, 3:6].float(), tgt_frac_pre)
    bce_frac_post = F.binary_cross_entropy_with_logits(ax_pos_raw[post_idx, 3:6].float(), tgt_frac_post)
    loss_aux6 = (
        0.75 * ce_3way_2b
        + 0.65 * ce_3way_1b
        + (0.90 * float(sym_mult)) * sym3_logit_pen
        + (1.50 * float(sym_mult)) * sym3_prob_pen
        + 0.55 * (0.60 * bce_frac_pre + 0.40 * bce_frac_post)
    )

    # Explicit Value-Head Pairwise Ranking Loss on 1B afterstate value predictions `v_pred_pad [B_nd, K_max]`
    # Verified sign convention: higher `v_1b_f[post_n]` corresponds to higher `q_pad` (acting side's perspective).
    vr_w = float(val_rank_weight)

    def _calc_val_rank_loss():
        v_pred_pad = v_1b_f[post_n]  # [B_nd, K_max] in [-1, 1]
        dv = v_pred_pad.unsqueeze(2) - v_pred_pad.unsqueeze(1)
        p_win_root = aux6_pre_t[:, 0]
        is_con_pwin = (p_win_root >= 0.25) & (p_win_root <= 0.75)
        vrank_node_w = torch.where(
            is_con_pwin,
            torch.full_like(p_win_root, float(val_rank_contested_mult)),
            torch.ones_like(p_win_root),
        )
        dq_min_vrank = float(val_rank_delta) * 350.0
        vrank_valid = (
            k_mask.unsqueeze(2)
            & k_mask.unsqueeze(1)
            & (dq >= dq_min_vrank)
            & (dq > 0.0)
            & (se_i < 40.0)
            & (se_j < 40.0)
            & (z_snr >= PAIR_MIN_SNR_Z)
        )
        if vrank_valid.any():
            w_vrank = vrank_valid.float() * vrank_node_w.view(-1, 1, 1)
            margin_term = -float(val_rank_beta) * dv * torch.sign(dq)
            l_vrank_mat = torch.where(vrank_valid, F.softplus(margin_term), torch.zeros_like(dv))
            return (w_vrank * l_vrank_mat).sum() / (w_vrank.sum() + 1e-6)
        return v_pred_pad.sum() * 0.0

    if vr_w > 0.0:
        loss_vrank = _calc_val_rank_loss()
    else:
        with torch.no_grad():
            loss_vrank = _calc_val_rank_loss()

    pa_w = float(prior_anchor_weight)
    if anchor_model is not None and pa_w > 0.0:
        with torch.no_grad(), torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=use_bf16):
            h_anc = anchor_model._encode_clean_board(ent_clean, batch["pair"], glob_clean)
            v_anc_1b = torch.tanh(anchor_model._eval_val_raw(h_anc, ent_clean, glob_clean))
            ax_anc_raw = anchor_model.aux_head(h_anc)
            aux_anc_all = torch.cat(
                [torch.softmax(ax_anc_raw[:, :3], dim=-1), torch.sigmoid(ax_anc_raw[:, 3:])], dim=-1
            )
            logits_anc_raw = anchor_model.score_candidates_set(
                h_anc[pre_n].unsqueeze(1),
                h_anc[post_n],
                batch["cand_pad"],
                v_anc_1b[pre_n].unsqueeze(1),
                v_anc_1b[post_n],
                aux_anc_all[post_n],
                k_mask,
                g_open=g_open,
            )
        km_f = k_mask.float()
        logits_anc_m = logits_anc_raw.float().masked_fill(~k_mask, -1e4)
        log_p0 = F.log_softmax(logits_anc_m, dim=-1)
        p0 = torch.exp(log_p0) * km_f
        kl_pa_node = (p0 * (log_p0.clamp(min=-20.0) - log_p.clamp(min=-20.0)) * km_f).sum(dim=-1).clamp(min=0.0)
        valid_pa = (k_mask.sum(dim=-1) >= 2).float()
        loss_p_anchor = (kl_pa_node * valid_pa).sum() / valid_pa.sum().clamp(min=1.0)
    else:
        loss_p_anchor = logits_raw.sum() * 0.0

    loss_tot = 1.00 * loss_kl + 2.30 * loss_pair + float(val_weight) * loss_val + float(aux_weight) * loss_aux6
    if vr_w > 0.0:
        loss_tot = loss_tot + vr_w * loss_vrank
    if anchor_model is not None and pa_w > 0.0:
        loss_tot = loss_tot + pa_w * loss_p_anchor
    return loss_tot, {
        "tot": float(loss_tot.item()),
        "kl": float(loss_kl.item()),
        "pair": float(loss_pair.item()),
        "val": float(loss_val.item()),
        "aux": float(loss_aux6.item()),
        "vrank": float(loss_vrank.item()),
        "p_anchor": float(loss_p_anchor.item()),
        "sym_v": float(v_sym_pen.item()),
        "sym_3w": float(sym3_logit_pen.item()),
    }


def _evaluate_val_v5_g87(model, recs: List[Dict[str, object]], device, microbatch: int = 48) -> Dict[str, float]:
    """Unbiased CRN64 validator passing `g_open` cleanly to `score_candidates_set` and tracking pre-contact PairAUC."""
    import torch
    from tools.headless_bb.ml.ranker_net import compute_g_open_torch, swap_perspective_tensors

    model.eval()
    pair10_ok = pair10_tot = pair10_con_ok = pair10_con_tot = 0.0
    pair10_con_pwin_ok = pair10_con_pwin_tot = 0.0
    val_pair10_ok = val_pair10_tot = 0.0
    val_pair10_con_pwin_ok = val_pair10_con_pwin_tot = 0.0
    n_con_pwin_nodes = 0
    pair_open_ok = pair_open_tot = 0.0
    pair_snr_ok = pair_snr_tot = 0.0
    top1_gain = oracle_gain = 0.0
    val_mae_2b = val_mae_1b = mae_1b_vs_2b = 0.0
    sym3_1b_max = 0.0
    sym3_1b_sum = 0.0
    p3_mae_sum = 0.0
    aloss_mae_sum = 0.0
    eclr_mae_sum = 0.0
    val_n = 0
    eco_p10_ok = [0.0, 0.0, 0.0, 0.0]
    eco_p10_tot = [0.0, 0.0, 0.0, 0.0]

    with torch.inference_mode():
        for i in range(0, len(recs), microbatch):
            sub = recs[i : i + microbatch]
            batch = _collate_microbatch_v5(sub, device)
            with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                h_all, v_2b_all, v_pos_raw, _, aux_2b_all, _, aux_pos_raw, _ = model.forward_board_train_g84(
                    batch["ent"], batch["pair"], batch["glob"]
                )
                aux_1b_all = model._activate_aux_1b(aux_pos_raw)
                v_1b_all = torch.tanh(v_pos_raw)
                pre_n = batch["pre_node_idx"]
                post_n = batch["post_node_idx"]
                g_open = compute_g_open_torch(batch["ent"][pre_n], batch["glob"][pre_n])
                logits_pad = model.score_candidates_set(
                    h_all[pre_n].unsqueeze(1),
                    h_all[post_n],
                    batch["cand_pad"],
                    v_1b_all[pre_n].unsqueeze(1),
                    v_1b_all[post_n],
                    aux_1b_all[post_n],
                    batch["k_mask"],
                    g_open=g_open,
                )
                es, ps, gs = swap_perspective_tensors(batch["ent"][pre_n], batch["pair"][pre_n], batch["glob"][pre_n])
                _, _, aux_1b_sw = model.forward_board_1b(es, ps, gs)

            logits_np = logits_pad.float().cpu().numpy()
            g_open_np = g_open.float().cpu().numpy()
            v_pre_2b = v_2b_all[pre_n].float().cpu().numpy()
            v_pre_1b = v_1b_all[pre_n].float().cpu().numpy()
            v_post_1b_np = v_1b_all[post_n].float().cpu().numpy()
            ax1_pre = aux_1b_all[pre_n].float().cpu().numpy()
            ax1_sw = aux_1b_sw.float().cpu().numpy()
            ax_tgt_pre = batch["aux6_pre"].float().cpu().numpy()

            d_pw = np.abs(ax1_sw[:, 0] - ax1_pre[:, 2])
            d_pt = np.abs(ax1_sw[:, 1] - ax1_pre[:, 1])
            d_pl = np.abs(ax1_sw[:, 2] - ax1_pre[:, 0])
            d_max_b = np.maximum(d_pw, np.maximum(d_pt, d_pl))
            sym3_1b_max = max(sym3_1b_max, float(d_max_b.max()))
            sym3_1b_sum += float(d_max_b.sum())
            p3_mae_sum += float(np.abs(ax1_pre[:, :3] - ax_tgt_pre[:, :3]).mean(axis=-1).sum())
            aloss_mae_sum += float(np.abs(ax1_pre[:, 3] - ax_tgt_pre[:, 3]).sum())
            eclr_mae_sum += float(np.abs(ax1_pre[:, 4] - ax_tgt_pre[:, 4]).sum())

            for bi, r in enumerate(sub):
                k = int(r["k"])
                eco = int(r["eco_id"])
                is_open = float(g_open_np[bi]) >= 0.5
                sc = logits_np[bi, :k]
                qs = np.asarray(r["q"], dtype=np.float32)
                qsym = np.asarray(r.get("q_sym", qs), dtype=np.float32)
                ex_q = np.exp(np.clip((qs - float(np.max(qs))) / SOFTMAX_TAU, -20.0, 0.0))
                pi_q = ex_q / max(1e-9, float(ex_q.sum()))
                v_root_true = 0.5 * float(qsym[0]) + 0.5 * float(np.dot(pi_q, qsym))
                vt = math.tanh(v_root_true / VALUE_SCALE)
                val_mae_2b += abs(float(v_pre_2b[bi]) - vt)
                val_mae_1b += abs(float(v_pre_1b[bi]) - vt)
                mae_1b_vs_2b += abs(float(v_pre_1b[bi]) - float(v_pre_2b[bi]))
                val_n += 1
                top1_gain += float(qs[int(np.argmax(sc))] - qs[0])
                oracle_gain += float(qs[int(np.argmax(qs))] - qs[0])
                is_con = abs(float(qsym[0])) <= CONTESTED_Q_MAX
                p_win_root = float(ax_tgt_pre[bi, 0])
                is_con_pwin = (0.25 <= p_win_root <= 0.75)
                if is_con_pwin:
                    n_con_pwin_nodes += 1
                vp = v_post_1b_np[bi, :k]
                ses = r.get("se")
                for a in range(k):
                    for b_i in range(k):
                        dq = float(qs[a] - qs[b_i])
                        if dq >= 10.0:
                            pair10_tot += 1.0
                            ok = 1.0 if sc[a] > sc[b_i] else (0.5 if sc[a] == sc[b_i] else 0.0)
                            pair10_ok += ok
                            v_ok = 1.0 if vp[a] > vp[b_i] else (0.5 if vp[a] == vp[b_i] else 0.0)
                            val_pair10_tot += 1.0
                            val_pair10_ok += v_ok
                            if is_open:
                                pair_open_tot += 1.0
                                pair_open_ok += ok
                            if ses is not None and len(ses) == k:
                                se_ab = float(ses[b_i]) if a == 0 else (float(ses[a]) if b_i == 0 else 0.5 * float(ses[a] + ses[b_i]))
                                if dq / max(4.0, se_ab) >= 1.5:
                                    pair_snr_tot += 1.0
                                    pair_snr_ok += ok
                            if is_con:
                                pair10_con_tot += 1.0
                                pair10_con_ok += ok
                            if is_con_pwin:
                                pair10_con_pwin_tot += 1.0
                                pair10_con_pwin_ok += ok
                                val_pair10_con_pwin_tot += 1.0
                                val_pair10_con_pwin_ok += v_ok
                            if 0 <= eco < 4:
                                eco_p10_tot[eco] += 1.0
                                eco_p10_ok[eco] += ok

    n_nd = max(1, val_n)
    return {
        "pair_auc_10": 100.0 * pair10_ok / max(1.0, pair10_tot),
        "pair_auc_10_contested": 100.0 * pair10_con_ok / max(1.0, pair10_con_tot),
        "pair_auc_10_contested_pwin": 100.0 * pair10_con_pwin_ok / max(1.0, pair10_con_pwin_tot),
        "n_contested_pwin_nodes": int(n_con_pwin_nodes),
        "n_contested_pwin_pairs": int(pair10_con_pwin_tot),
        "val_pair_auc_10": 100.0 * val_pair10_ok / max(1.0, val_pair10_tot),
        "val_pair_auc_10_contested_pwin": 100.0 * val_pair10_con_pwin_ok / max(1.0, val_pair10_con_pwin_tot),
        "pair_auc_open": 100.0 * pair_open_ok / max(1.0, pair_open_tot),
        "pair_auc_snr": 100.0 * pair_snr_ok / max(1.0, pair_snr_tot),
        "pale_auc_10": 100.0 * eco_p10_ok[0] / max(1.0, eco_p10_tot[0]),
        "liv_auc_10": 100.0 * eco_p10_ok[1] / max(1.0, eco_p10_tot[1]),
        "beast_auc_10": 100.0 * eco_p10_ok[2] / max(1.0, eco_p10_tot[2]),
        "mirror_auc_10": 100.0 * eco_p10_ok[3] / max(1.0, eco_p10_tot[3]),
        "top1_gain": top1_gain / n_nd,
        "oracle_gain": oracle_gain / n_nd,
        "val_mae": val_mae_2b / n_nd,
        "val_mae_1b": val_mae_1b / n_nd,
        "mae_1b_vs_2b": mae_1b_vs_2b / n_nd,
        "p3_mae": p3_mae_sum / n_nd,
        "aloss_mae": aloss_mae_sum / n_nd,
        "eclr_mae": eclr_mae_sum / n_nd,
        "sym3_1b_mae": sym3_1b_sum / n_nd,
        "sym3_1b_max": sym3_1b_max,
    }


def _load_ckpt_into_model_g87(model, ckpt_path: pathlib.Path, device) -> str:
    import torch
    from tools.headless_bb.ml.ranker_net import init_gen87_optional_heads_from_base

    ck = torch.load(ckpt_path, map_location=device, weights_only=False)
    sd = ck["state_dict"]
    own = model.state_dict()
    matched = {}
    skipped = []
    for k, v in sd.items():
        if k in own and own[k].shape == v.shape:
            matched[k] = v
        else:
            skipped.append(k)
    res = model.load_state_dict(matched, strict=False)
    # Zero-jump warm-start whenever new Scheme 1 or Scheme 2 heads were missing from source checkpoint
    missing_set = set(res.missing_keys)
    if any(k.startswith(("delta_fc2_open.", "val_head_attr.", "val_moe_gate.")) for k in missing_set):
        init_gen87_optional_heads_from_base(model)
    return f"matched={len(matched)}/{len(own)}, missing={len(res.missing_keys)}, skipped={len(skipped)}"


def _export_and_check_pt_sym(model, ckpt: dict, val64_recs: list, device, ckpt_out: pathlib.Path, onnx_out: pathlib.Path, head_out: pathlib.Path) -> None:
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

    export_afterstate_gen79_to_onnx(model, onnx_out, head_out)
    bm = ckpt["val64_metrics"]
    n_params = int(ckpt.get("n_params", sum(p.numel() for p in model.parameters())))
    print(
        f"\n=== GEN 87 EXPORT COMPLETE ===\n"
        f"Params={n_params:,} ({n_params/1e6:.2f}M) | dual_head={model.use_dual_policy_head} moe_val={model.use_moe_val_head}\n"
        f"Exact PyTorch 2B: |V++V-|={anti_err:.2e}, |P3_swap|={sym3_2b_err:.2e}\n"
        f"Unbiased CRN64_G87: PairAUC={bm['pair_auc_10']:.2f}% (Open={bm.get('pair_auc_open', 0.0):.2f}%, "
        f"Contested={bm['pair_auc_10_contested']:.2f}%, SNR={bm['pair_auc_snr']:.2f}%)\n"
        f"  ValMAE={bm['val_mae']:.4f} (1B={bm['val_mae_1b']:.4f}) | 1B-vs-2B MAE={bm['mae_1b_vs_2b']:.4f} | "
        f"P3_MAE={bm['p3_mae']:.4f} | Sym3_1B_MAE={bm['sym3_1b_mae']:.4f}\n"
        f"Exported: {ckpt_out.name} | {onnx_out.name} ({_sha256_file(onnx_out)[:12]}) | {head_out.name} ({_sha256_file(head_out)[:12]})",
        flush=True,
    )


def _collect_shard_paths(args) -> List[pathlib.Path]:
    shard_paths: List[pathlib.Path] = []
    for sd_s in [x.strip() for x in args.shard_dir.split(",") if x.strip()]:
        sp_list = sorted(pathlib.Path(sd_s).glob("shard_*.zbin"))
        if args.max_shards > 0:
            sp_list = sp_list[: args.max_shards]
        shard_paths.extend(sp_list)
    if args.replay_dir and args.replay_shards > 0:
        for rd_s in [x.strip() for x in args.replay_dir.split(",") if x.strip()]:
            rpaths = sorted(pathlib.Path(rd_s).glob("shard_*.zbin"))[: args.replay_shards]
            shard_paths.extend(rpaths)
            print(f"[Replay G87] Mixed {len(rpaths)} replay shards from {rd_s}", flush=True)
    return shard_paths


def train_and_export_g87(args) -> None:
    """Pure PyTorch CUDA BF16 training & ONNX/Head export (`ZERO` ORT/TRT initialization)."""
    import torch
    import torch.nn.functional as F
    from tools.headless_bb.ml.ranker_net import (
        F_CAND,
        F_ENT,
        F_GLOBAL,
        build_gen87_afterstate_10m,
        unpack_afterstate_binary,
    )

    assert args.val_zbin, "--val-zbin is required for --train-only"

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(
        f"[Train Gen87 Pure-PyTorch] Device={device} "
        f"({torch.cuda.get_device_name(0) if device.type == 'cuda' else 'CPU'}) "
        f"| dual_policy_head={args.dual_policy_head} moe_val_head={args.moe_val_head} freeze_backbone={args.freeze_backbone}",
        flush=True,
    )

    shard_paths = _collect_shard_paths(args)
    assert shard_paths, f"No shards found in {args.shard_dir}"

    val64_path = pathlib.Path(args.val_zbin)
    assert val64_path.exists(), f"Missing unbiased Gen 87 validation set: {val64_path}"
    val64_recs = unpack_afterstate_binary(zlib.decompress(val64_path.read_bytes()))
    print(f"[Val CRN64_G87] {len(val64_recs):,} nodes | {_summarize_shard_v5(val64_recs)}", flush=True)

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
        "use_dual_policy_head": bool(args.dual_policy_head),
        "use_moe_val_head": bool(args.moe_val_head),
    }
    model = build_gen87_afterstate_10m(
        dropout=args.dropout,
        use_dual_policy_head=args.dual_policy_head,
        use_moe_val_head=args.moe_val_head,
    ).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    print(
        f"[Model Gen87] params={n_params:,} ({n_params/1e6:.2f}M) | "
        f"dual_policy={args.dual_policy_head} moe_val={args.moe_val_head}",
        flush=True,
    )

    if args.init_ckpt and pathlib.Path(args.init_ckpt).exists():
        ws_msg = _load_ckpt_into_model_g87(model, pathlib.Path(args.init_ckpt), device)
        print(f"[WarmStart] From {args.init_ckpt}: {ws_msg}", flush=True)

    init_m = _evaluate_val_v5_g87(model, val64_recs, device, microbatch=48)
    print(
        f"[Init Eval] CRN64={init_m['pair_auc_10']:.2f}%(open={init_m['pair_auc_open']:.2f}% "
        f"con={init_m['pair_auc_10_contested']:.2f}% snr={init_m['pair_auc_snr']:.2f}%) "
        f"ValMAE={init_m['val_mae']:.4f} 1B2B={init_m['mae_1b_vs_2b']:.4f} P3MAE={init_m['p3_mae']:.4f} Sym3_1B={init_m['sym3_1b_mae']:.4f}",
        flush=True,
    )

    s0_n = len(unpack_afterstate_binary(zlib.decompress(shard_paths[0].read_bytes())))
    est_ep_nodes = len(shard_paths) * s0_n
    steps_per_ep = max(1, est_ep_nodes // (args.microbatch * args.grad_accum))
    total_steps = max(100, steps_per_ep * args.epochs)
    warmup_steps = max(20, int(0.06 * total_steps))

    fast_params = []
    base_params = []
    for nm, p in model.named_parameters():
        is_head = nm.startswith(("ent_in.", "aux_head.", "delta_", "val_head", "val_moe_gate."))
        if args.freeze_backbone and not nm.startswith(("delta_", "val_head", "val_moe_gate.", "aux_head.")):
            p.requires_grad = False
            continue
        if is_head:
            fast_params.append(p)
        else:
            base_params.append(p)
    param_groups = []
    if base_params:
        param_groups.append({"params": base_params, "lr": args.lr * args.backbone_lr_mult})
    if fast_params:
        param_groups.append({"params": fast_params, "lr": args.lr})
    opt = torch.optim.AdamW(param_groups, weight_decay=2e-2, betas=(0.9, 0.98))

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
                    loss, m = _compute_losses_gen87(
                        model,
                        batch,
                        use_bf16=(device.type == "cuda"),
                        val_weight=args.val_weight,
                        aux_weight=args.aux_weight,
                        sym_mult=args.sym_mult,
                        z_blend=cur_zb,
                        precontact_boost=args.precontact_boost,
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

        v64 = _evaluate_val_v5_g87(model, val64_recs, device, microbatch=48)
        ep_dt = time.perf_counter() - ep_t0
        cur_lr = opt.param_groups[-1]["lr"]
        print(
            f"[G87 Ep {ep:02d}/{args.epochs:02d} {ep_dt:5.1f}s zb={ep_zb:.2f} | nd={ep_nodes:,} st={ep_states:,} VRAM={peak_vram_gb:.2f}GB lr={cur_lr:.2e}] "
            f"L={loss_acc['tot']/max(1,loss_cnt):.3f}(kl={loss_acc['kl']/max(1,loss_cnt):.3f} pr={loss_acc['pair']/max(1,loss_cnt):.3f} "
            f"v={loss_acc['val']/max(1,loss_cnt):.3f} ax={loss_acc['aux']/max(1,loss_cnt):.3f}) | "
            f"CRN64={v64['pair_auc_10']:.2f}%(open={v64['pair_auc_open']:.2f}% con={v64['pair_auc_10_contested']:.2f}% snr={v64['pair_auc_snr']:.2f}% "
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
                    "version": 11,
                    "gen": 87,
                    "arch": "HexAfterstateNetGen87_10M",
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
                f"  -> Saved NEW BEST Gen87 ({ckpt_out.name}: CRN64={v64['pair_auc_10']:.2f}%, "
                f"Open={v64['pair_auc_open']:.2f}%, ValMAE={v64['val_mae']:.4f}, 1B2B={v64['mae_1b_vs_2b']:.4f})",
                flush=True,
            )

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

    _export_and_check_pt_sym(model, ckpt, val64_recs, device, ckpt_out, onnx_out, head_out)
    print(f"Total training wall: {(time.perf_counter()-t_train0)/60.0:.1f} min", flush=True)


def run_soup_g87(args) -> None:
    """Pure PyTorch Model Soup averaging compatible checkpoints + unbiased CRN64 eval + ONNX/Head export."""
    import torch
    from tools.headless_bb.ml.ranker_net import build_gen87_afterstate_10m, unpack_afterstate_binary

    paths = [pathlib.Path(x.strip()) for x in args.soup_ckpts.split(",") if x.strip()]
    assert len(paths) >= 2, f"Need >=2 checkpoints for Model Soup, got {paths}"
    ckpts = [torch.load(p, map_location="cpu", weights_only=False) for p in paths]
    cfg = dict(ckpts[0].get("cfg", {}))
    dual_p = bool(cfg.get("use_dual_policy_head", False))
    moe_v = bool(cfg.get("use_moe_val_head", False))

    if args.soup_weights:
        w = [float(x) for x in args.soup_weights.split(",")]
        assert len(w) == len(ckpts)
        wsum = sum(w)
        w = [x / wsum for x in w]
    else:
        w = [1.0 / len(ckpts)] * len(ckpts)

    avg_sd = {}
    for k, v0 in ckpts[0]["state_dict"].items():
        if v0.is_floating_point():
            acc = v0.float() * w[0]
            for wi, ck in zip(w[1:], ckpts[1:]):
                acc = acc + ck["state_dict"][k].float() * wi
            avg_sd[k] = acc.to(v0.dtype)
        else:
            avg_sd[k] = v0.clone()

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    model = build_gen87_afterstate_10m(dropout=0.0, use_dual_policy_head=dual_p, use_moe_val_head=moe_v).to(device)
    model.load_state_dict(avg_sd)

    assert args.val_zbin, "--val-zbin is required for --soup-only"
    val64_recs = unpack_afterstate_binary(zlib.decompress(pathlib.Path(args.val_zbin).read_bytes()))
    v64 = _evaluate_val_v5_g87(model, val64_recs, device, microbatch=48)

    ckpt_out = pathlib.Path(args.out_ckpt)
    onnx_out = pathlib.Path(args.out_onnx)
    head_out = pathlib.Path(args.out_head)
    ckpt_out.parent.mkdir(parents=True, exist_ok=True)
    soup_ckpt = {
        "version": 11,
        "gen": 87,
        "arch": "HexAfterstateNetGen87_10M_Soup",
        "cfg": cfg,
        "soup_sources": [p.name for p in paths],
        "soup_weights": w,
        "state_dict": avg_sd,
        "val64_metrics": v64,
        "n_params": sum(p.numel() for p in model.parameters()),
    }
    torch.save(soup_ckpt, ckpt_out)
    print(f"[Model Soup G87] Averaged {[p.name for p in paths]} w={[round(x,3) for x in w]}", flush=True)
    _export_and_check_pt_sym(model, soup_ckpt, val64_recs, device, ckpt_out, onnx_out, head_out)


def dump_pt_ref_g87(args) -> None:
    """`--dump-pt-ref`: Pure PyTorch CUDA pass dumping 32-board FP32 reference values on `val_crn64_gen87.zbin`."""
    import torch
    from tools.headless_bb.ml.ranker_net import build_gen87_afterstate_10m, unpack_afterstate_binary

    assert args.val_zbin, "--val-zbin is required for --dump-pt-ref"

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    ck = torch.load(pathlib.Path(args.out_ckpt), map_location=device, weights_only=False)
    cfg = ck.get("cfg", {})
    model = build_gen87_afterstate_10m(
        dropout=0.0,
        use_dual_policy_head=bool(cfg.get("use_dual_policy_head", False)),
        use_moe_val_head=bool(cfg.get("use_moe_val_head", False)),
    ).to(device)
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
    print(f"[Dump PT Ref G87] Saved 32-board FP32 PyTorch ref -> {ref_p}", flush=True)


def verify_onnx_trt_g87(args) -> None:
    """`--verify-onnx-only`: Pure Rust ORT TRT FP16 pass (ZERO PyTorch CUDA!) checking latency & 5-eco GPU symmetry."""
    import headless_bb_rs as rs
    from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference

    ox_p = pathlib.Path(args.out_onnx)
    hd_p = pathlib.Path(args.out_head)
    assert ox_p.exists() and hd_p.exists(), f"Missing exported ONNX/head: {ox_p} / {hd_p}"

    inf = Gen79AfterstateInference(onnx_path=ox_p, head_path=hd_p, prefer_trt=True)
    print(f"[Verify TRT FP16 G87] Loaded {ox_p.name} ({inf.ort_info})", flush=True)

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

    ok_lat = p50_64 <= 4.5 and p50_128 <= 8.8
    ok_sym = (aux_dim == 6) and (max_v_anti == 0.0) and (max_p3_2b < 1e-4) and (max_pto_2b < 1e-4) and (max_psum < 2e-3)
    print(
        f"=== [STAGE 3 G87 RUST TRT GATES] lat={ok_lat} | sym={ok_sym} (checked={checked}, aux_dim={aux_dim}, "
        f"max_v_anti={max_v_anti:.2e}, max_p3_2b={max_p3_2b:.2e}, max_p3_1b={max_p3_1b:.4f}, max_psum={max_psum:.2e}) ===",
        flush=True,
    )
    assert ok_lat and ok_sym, "Stage 3 G87 Rust TRT gate failed!"


def verify_parity_trt_g87(args) -> None:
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
    print(f"[Verify Parity G87] Active providers={active_eps}", flush=True)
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
        f"  [PT FP32 vs TRT FP16 Parity G87] max_val_err={max_val_err:.5f} (mean={mean_val_err:.5f}, gate <=0.004) | "
        f"max_aux_err={max_aux_err:.5f} (mean={mean_aux_err:.5f}) | PASS={ok_par}",
        flush=True,
    )
    assert ok_par, f"Stage 3 G87 TRT parity gate failed: max_val_err={max_val_err:.5f} > 0.004!"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--train-only", action="store_true")
    ap.add_argument("--soup-only", action="store_true")
    ap.add_argument("--dump-pt-ref", action="store_true")
    ap.add_argument("--verify-onnx-only", action="store_true")
    ap.add_argument("--verify-parity-only", action="store_true")

    ap.add_argument("--shard-dir", default="", help="Comma-separated shard directories")
    ap.add_argument("--max-shards", type=int, default=0)
    ap.add_argument("--replay-dir", default="", help="Comma-separated replay shard directories")
    ap.add_argument("--replay-shards", type=int, default=0)
    ap.add_argument("--val-zbin", default="")
    ap.add_argument("--pt-ref-out", default="")

    ap.add_argument("--soup-ckpts", default="", help="Comma-separated .pt paths for Model Soup")
    ap.add_argument("--soup-weights", default="", help="Optional comma-separated soup weights")

    ap.add_argument("--dual-policy-head", action="store_true", help="Gen 87 Scheme 1: Dual-Head CPU Prior (`G87H`)")
    ap.add_argument("--moe-val-head", action="store_true", help="Gen 87 Scheme 2: Swap-Invariant Soft-Gated MoE Value Head")
    ap.add_argument("--freeze-backbone", action="store_true", help="Freeze Transformer backbone and tune heads only")
    ap.add_argument("--precontact-boost", type=float, default=0.45, help="Smooth R1-R5 pre-contact policy weight boost")

    ap.add_argument("--init-ckpt", default=str(DATA_DIR / "gen86_afterstate.pt"))
    ap.add_argument("--out-ckpt", default=str(DATA_DIR / "gen87_afterstate.pt"))
    ap.add_argument("--out-onnx", default=str(DATA_DIR / "gen87_afterstate.onnx"))
    ap.add_argument("--out-head", default=str(DATA_DIR / "gen87_afterstate_head.bin"))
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
    ap.add_argument("--seed", type=int, default=8701)
    args = ap.parse_args()

    modes = [args.train_only, args.soup_only, args.dump_pt_ref, args.verify_onnx_only, args.verify_parity_only]
    if sum(1 for m in modes if m) != 1:
        raise SystemExit("ERROR: Specify exactly ONE mode flag (strict single-GPU-process isolation!).")

    if args.train_only:
        train_and_export_g87(args)
    elif args.soup_only:
        run_soup_g87(args)
    elif args.dump_pt_ref:
        dump_pt_ref_g87(args)
    elif args.verify_onnx_only:
        verify_onnx_trt_g87(args)
    elif args.verify_parity_only:
        verify_parity_trt_g87(args)


if __name__ == "__main__":
    main()
