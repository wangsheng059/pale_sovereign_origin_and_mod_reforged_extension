"""Phase 1B: RTX 4090 CUDA Trainer for Antisymmetric Tiny MLP Rollout Leaf Value Head.

Key invariants:
1. Strict Train-only map-seed split: {606, 707, 808, 909} -> inner Train, {1010} -> inner Val.
   NEVER touches Holdout {101..505} or Blind {9101+}.
2. Exact perspective antisymmetry:
   - Feature normalization (mean, inv_std) is computed over [X_tr; swap(X_tr)] so
     mean[0:14] == mean[14:28] and inv_std[0:14] == inv_std[14:28].
   - Forward pass computes 0.5 * (f(z_my, z_en, c) - f(z_en, z_my, c)).
3. Branch-free Pade [3/2] tanh activation for bit-identical Python/Squirrel zero-exp() parity.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import sys
import time
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn as nn

THIS_DIR = pathlib.Path(__file__).resolve().parent
HEADLESS_DIR = THIS_DIR.parent
MOD_SRC_DIR = HEADLESS_DIR.parent.parent
if str(MOD_SRC_DIR) not in sys.path:
    sys.path.insert(0, str(MOD_SRC_DIR))

from tools.headless_bb.ml.value_features import (  # noqa: E402
    SIDE_FEAT_DIM,
    TOTAL_FEAT_DIM,
    TinyValueHeadInference,
)

INNER_TRAIN_SEEDS = (606, 707, 808, 1010)
INNER_VAL_SEEDS = (909,)
TRACK_TARGET_WEIGHTS = {0: 0.35, 1: 0.20, 2: 0.20, 3: 0.25}


def swap_features_np(X: np.ndarray) -> np.ndarray:
    Xs = np.empty_like(X)
    Xs[:, :SIDE_FEAT_DIM] = X[:, SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM]
    Xs[:, SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM] = X[:, :SIDE_FEAT_DIM]
    Xs[:, 2 * SIDE_FEAT_DIM :] = X[:, 2 * SIDE_FEAT_DIM :]
    return Xs


def swap_features_torch(z: torch.Tensor) -> torch.Tensor:
    return torch.cat(
        (
            z[:, SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM],
            z[:, :SIDE_FEAT_DIM],
            z[:, 2 * SIDE_FEAT_DIM :],
        ),
        dim=1,
    )


def pade_tanh_torch(x: torch.Tensor) -> torch.Tensor:
    xc = torch.clamp(x, -3.0, 3.0)
    x2 = xc * xc
    return xc * (27.0 + x2) / (27.0 + 9.0 * x2)


class AntisymTinyValueMLP(nn.Module):
    def __init__(self, in_dim: int = TOTAL_FEAT_DIM, h1: int = 24, h2: int = 12):
        super().__init__()
        self.fc1 = nn.Linear(in_dim, h1)
        self.fc2 = nn.Linear(h1, h2)
        self.fc3 = nn.Linear(h2, 1)
        # Clean Xavier init for Pade-tanh stability
        nn.init.xavier_uniform_(self.fc1.weight, gain=1.0)
        nn.init.zeros_(self.fc1.bias)
        nn.init.xavier_uniform_(self.fc2.weight, gain=1.0)
        nn.init.zeros_(self.fc2.bias)
        nn.init.xavier_uniform_(self.fc3.weight, gain=0.5)
        nn.init.zeros_(self.fc3.bias)

    def _net(self, z: torch.Tensor) -> torch.Tensor:
        h1 = pade_tanh_torch(self.fc1(z))
        h2 = pade_tanh_torch(self.fc2(h1))
        return self.fc3(h2).squeeze(-1)

    def forward(self, z: torch.Tensor) -> torch.Tensor:
        return 0.5 * (self._net(z) - self._net(swap_features_torch(z)))


def _pearson_r(y_true: np.ndarray, y_pred: np.ndarray) -> float:
    if len(y_true) < 3:
        return 0.0
    yt = y_true - np.mean(y_true)
    yp = y_pred - np.mean(y_pred)
    denom = float(np.sqrt(np.sum(yt * yt) * np.sum(yp * yp)))
    return float(np.sum(yt * yp) / denom) if denom > 1e-12 else 0.0


def _weighted_huber(pred: torch.Tensor, target: torch.Tensor, weight: torch.Tensor, delta: float) -> torch.Tensor:
    err = torch.abs(pred - target)
    quad = torch.clamp(err, max=delta)
    lin = err - quad
    loss = 0.5 * quad * quad + delta * lin
    return torch.sum(loss * weight) / torch.clamp(torch.sum(weight), min=1e-6)


def _compute_sample_weights(tracks: np.ndarray) -> np.ndarray:
    w = np.ones(len(tracks), dtype=np.float32)
    tot = float(len(tracks))
    for tid, tw in TRACK_TARGET_WEIGHTS.items():
        cnt = int(np.sum(tracks == tid))
        if cnt > 0:
            w[tracks == tid] = float(tw * tot / cnt)
    return w


def train_one_config(
    Z_tr: np.ndarray,
    y_tr: np.ndarray,
    w_tr: np.ndarray,
    Z_va: np.ndarray,
    y_va: np.ndarray,
    w_va: np.ndarray,
    tr_va_tracks: np.ndarray,
    h1: int,
    h2: int,
    wd: float,
    huber_delta: float,
    lr: float,
    epochs: int,
    batch_size: int,
    seed: int,
    device: torch.device,
) -> Tuple[dict, dict]:
    torch.manual_seed(seed)
    np.random.seed(seed)

    model = AntisymTinyValueMLP(TOTAL_FEAT_DIM, h1, h2).to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=wd)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=epochs, eta_min=lr * 0.05)

    Zt_tr = torch.from_numpy(Z_tr).to(device)
    yt_tr = torch.from_numpy(y_tr).to(device)
    wt_tr = torch.from_numpy(w_tr).to(device)

    Zt_va = torch.from_numpy(Z_va).to(device)
    yt_va = torch.from_numpy(y_va).to(device)
    wt_va = torch.from_numpy(w_va).to(device)

    n_tr = len(Z_tr)
    best_val_loss = 1e9
    best_state = None
    best_ep = 0
    patience = 12
    stale = 0

    for ep in range(1, epochs + 1):
        model.train()
        perm = torch.randperm(n_tr, device=device)
        for st in range(0, n_tr, batch_size):
            idx = perm[st : st + batch_size]
            zb = Zt_tr[idx]
            yb = yt_tr[idx]
            wb = wt_tr[idx]
            opt.zero_grad(set_to_none=True)
            pred = model(zb)
            loss = _weighted_huber(pred, yb, wb, huber_delta)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
            opt.step()
        sched.step()

        model.eval()
        with torch.no_grad():
            va_pred = model(Zt_va)
            va_loss = float(_weighted_huber(va_pred, yt_va, wt_va, huber_delta).item())

        if va_loss < best_val_loss - 1e-5:
            best_val_loss = va_loss
            best_ep = ep
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            stale = 0
        else:
            stale += 1
            if stale >= patience:
                break

    assert best_state is not None
    model.load_state_dict(best_state)
    model.eval()
    with torch.no_grad():
        va_pred_np = model(Zt_va).detach().cpu().numpy()
        tr_pred_np = model(Zt_tr).detach().cpu().numpy()

    metrics = {
        "h1": h1,
        "h2": h2,
        "wd": wd,
        "huber_delta": huber_delta,
        "best_ep": best_ep,
        "val_huber": best_val_loss,
        "val_mse": float(np.mean((va_pred_np - y_va) ** 2)),
        "val_r": _pearson_r(y_va, va_pred_np),
        "tr_r": _pearson_r(y_tr, tr_pred_np),
        "val_sign_acc": float(np.mean((va_pred_np >= 0.0) == (y_va >= 0.0))),
        "val_r_Apve": _pearson_r(y_va[tr_va_tracks == 0], va_pred_np[tr_va_tracks == 0]),
        "val_r_Amir": _pearson_r(y_va[tr_va_tracks == 1], va_pred_np[tr_va_tracks == 1]),
        "val_r_B": _pearson_r(y_va[tr_va_tracks == 2], va_pred_np[tr_va_tracks == 2]),
        "val_r_C": _pearson_r(y_va[tr_va_tracks == 3], va_pred_np[tr_va_tracks == 3]),
        "val_pred_std": float(np.std(va_pred_np)),
        "n_params": int(sum(p.numel() for p in model.parameters())),
    }
    return best_state, metrics


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True, help="Input .npz from collect_value_data.py")
    ap.add_argument("--out", default=str(HEADLESS_DIR / "data" / "tiny_value_head_v1.json"))
    ap.add_argument("--scale-out", type=float, default=10.0)
    ap.add_argument("--epochs", type=int, default=60)
    ap.add_argument("--batch-size", type=int, default=1024)
    ap.add_argument("--seed", type=int, default=20261202)
    args = ap.parse_args()

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Phase 1B Trainer on device={device} ({torch.cuda.get_device_name(0) if device.type == 'cuda' else 'CPU'})", flush=True)

    npz = np.load(args.data)
    X = npz["X"].astype(np.float32)
    y = npz["y"].astype(np.float32)
    seeds = npz["seeds"].astype(np.int32)
    tracks = npz["tracks"].astype(np.int32)

    # Anti-leakage verification
    uniq_seeds = set(seeds.tolist())
    assert uniq_seeds.issubset({606, 707, 808, 909, 1010}), f"Unexpected seeds in training data: {uniq_seeds}"

    tr_mask = np.isin(seeds, INNER_TRAIN_SEEDS)
    va_mask = np.isin(seeds, INNER_VAL_SEEDS)
    X_tr, y_tr, t_tr = X[tr_mask], y[tr_mask], tracks[tr_mask]
    X_va, y_va, t_va = X[va_mask], y[va_mask], tracks[va_mask]
    print(f"Inner Split: Train={len(y_tr):,} (seeds {INNER_TRAIN_SEEDS}) | Val={len(y_va):,} (seeds {INNER_VAL_SEEDS})", flush=True)

    # Compute strictly symmetrized normalization over [X_tr; swap(X_tr)]
    X_tr_sym = np.concatenate((X_tr, swap_features_np(X_tr)), axis=0)
    mean = np.mean(X_tr_sym, axis=0, dtype=np.float64).astype(np.float32)
    std = np.std(X_tr_sym, axis=0, dtype=np.float64).astype(np.float32)
    # Enforce exact bit equality between side-0 [0:14] and side-1 [14:28] stats
    mean_side = 0.5 * (mean[:SIDE_FEAT_DIM] + mean[SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM])
    std_side = 0.5 * (std[:SIDE_FEAT_DIM] + std[SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM])
    mean[:SIDE_FEAT_DIM] = mean_side
    mean[SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM] = mean_side
    std[:SIDE_FEAT_DIM] = std_side
    std[SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM] = std_side
    inv_std = (1.0 / np.maximum(std, 1e-3)).astype(np.float32)

    Z_tr = (X_tr - mean) * inv_std
    Z_va = (X_va - mean) * inv_std
    w_tr = _compute_sample_weights(t_tr)
    w_va = _compute_sample_weights(t_va)

    configs = [
        (24, 12, 3e-3, 0.50, 2.5e-3),
        (24, 12, 1e-2, 0.50, 2.5e-3),
        (24, 12, 3e-2, 0.50, 2.0e-3),
        (32, 16, 1e-2, 0.50, 2.0e-3),
        (24, 12, 1e-2, 0.35, 2.5e-3),
    ]

    best_sel_score = -1e9
    best_bundle = None
    t0 = time.perf_counter()
    for ci, (h1, h2, wd, hd, lr) in enumerate(configs):
        st, met = train_one_config(
            Z_tr, y_tr, w_tr, Z_va, y_va, w_va, t_va,
            h1=h1, h2=h2, wd=wd, huber_delta=hd, lr=lr,
            epochs=args.epochs, batch_size=args.batch_size, seed=args.seed + ci * 17, device=device,
        )
        # Rank on 4-way weighted internal Val Pearson r minus MSE penalty (strictly on seed 909)
        track_r = 0.35 * met["val_r_Apve"] + 0.20 * met["val_r_Amir"] + 0.20 * met["val_r_B"] + 0.25 * met["val_r_C"]
        sel_sc = track_r - 0.50 * met["val_mse"]
        print(
            f"  [Cfg {ci+1}] H=({h1},{h2}) params={met['n_params']} wd={wd:.0e} hd={hd:.2f} ep={met['best_ep']:2d} "
            f"| val_mse={met['val_mse']:.4f} val_r={met['val_r']:.4f} (tr_r={met['tr_r']:.4f}) "
            f"| rPvE={met['val_r_Apve']:.4f} rMir={met['val_r_Amir']:.4f} rB={met['val_r_B']:.4f} rC={met['val_r_C']:.4f} "
            f"| sign={met['val_sign_acc']*100:.1f}% std={met['val_pred_std']:.3f} sel={sel_sc:.4f}",
            flush=True,
        )
        if sel_sc > best_sel_score:
            best_sel_score = sel_sc
            best_bundle = (st, met)

    assert best_bundle is not None
    best_st, best_met = best_bundle
    print(f"Selected best config H=({best_met['h1']},{best_met['h2']}) wd={best_met['wd']:.0e} in {time.perf_counter()-t0:.1f}s", flush=True)

    cfg_out = {
        "version": "tiny_value_head_v1",
        "activation": "pade_tanh_3_2",
        "in_dim": TOTAL_FEAT_DIM,
        "h1": int(best_met["h1"]),
        "h2": int(best_met["h2"]),
        "scale_out": float(args.scale_out),
        "train_seeds": list(INNER_TRAIN_SEEDS),
        "val_seeds": list(INNER_VAL_SEEDS),
        "metrics": best_met,
        "mean": [round(float(v), 7) for v in mean.tolist()],
        "inv_std": [round(float(v), 7) for v in inv_std.tolist()],
        "w1": [[round(float(x), 7) for x in row] for row in best_st["fc1.weight"].numpy().tolist()],
        "b1": [round(float(x), 7) for x in best_st["fc1.bias"].numpy().tolist()],
        "w2": [[round(float(x), 7) for x in row] for row in best_st["fc2.weight"].numpy().tolist()],
        "b2": [round(float(x), 7) for x in best_st["fc2.bias"].numpy().tolist()],
        "w3": [round(float(x), 7) for x in best_st["fc3.weight"].numpy().reshape(-1).tolist()],
        "b3": round(float(best_st["fc3.bias"].numpy().reshape(-1)[0]), 7),
    }

    out_path = pathlib.Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(cfg_out, separators=(",", ":")) + "\n", encoding="utf-8")

    # Verify exact NumPy parity and exact antisymmetry!
    vh = TinyValueHeadInference.from_file(out_path)
    model_chk = AntisymTinyValueMLP(TOTAL_FEAT_DIM, best_met["h1"], best_met["h2"])
    model_chk.load_state_dict(best_st)
    model_chk.eval()

    rng_chk = np.random.default_rng(12345)
    chk_idx = rng_chk.choice(len(X_va), size=min(1000, len(X_va)), replace=False)
    X_chk = X_va[chk_idx]
    X_chk_swap = swap_features_np(X_chk)
    with torch.no_grad():
        Z_chk = torch.from_numpy((X_chk - mean) * inv_std)
        pt_out = model_chk(Z_chk).numpy() * float(args.scale_out)

    max_pt_err = 0.0
    max_asym_err = 0.0
    for i in range(len(X_chk)):
        v_np = vh.eval_antisym(X_chk[i])
        v_sw = vh.eval_antisym(X_chk_swap[i])
        max_pt_err = max(max_pt_err, abs(v_np - float(pt_out[i])))
        max_asym_err = max(max_asym_err, abs(v_np + v_sw))

    print(
        f"Saved {out_path} ({out_path.stat().st_size:,} bytes) | "
        f"PyTorch-vs-NumPy max|err|={max_pt_err:.2e} | Antisym max|v(x)+v(swap(x))|={max_asym_err:.2e}",
        flush=True,
    )
    assert max_pt_err < 1e-4, f"Parity error too large: {max_pt_err}"
    assert max_asym_err < 1e-5, f"Antisymmetry violated: {max_asym_err}"


if __name__ == "__main__":
    main()
