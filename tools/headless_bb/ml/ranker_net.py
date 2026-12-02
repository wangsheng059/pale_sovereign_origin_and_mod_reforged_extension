"""Phase D.1: Hex-Graph Entity Transformer Candidate-Ranking & Antisymmetric Value Network.

Architecture:
  - Strictly public observations (only visible entities from `headless_bb_rs.extract_graph_features_json`).
  - Relative Hex-Graph Edge Attention Bias (hex dist, dx, dy, elevation diff, adjacent, LoS, same_side, in_range).
  - Cross-Attention Candidate Ranking Head scoring K<=4 legal candidates by relative CRN advantage `ΔQ`.
  - Structurally Perspective-Antisymmetric Value Head: `V(s) = 0.5 * (f_v(s) - f_v(swap(s)))`,
    guaranteeing `|V(s) + V(swap(s))| < 1e-5` by construction!
"""
from __future__ import annotations

import pathlib
import time
from typing import Dict, List, Optional, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

try:
    import headless_bb_rs as rs
except ImportError:
    rs = None


MAX_NN_ENTITIES = 32
F_ENT = 36
F_PAIR = 8
MAX_NN_CANDS = 4
F_CAND = 20
F_GLOBAL = 12


def swap_perspective_tensors(
    ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    """Deterministic perspective flip (Side 0 <-> Side 1) for exact antisymmetric value head."""
    ent_s = ent.clone()
    # Swap is_ally (col 1) <-> is_foe (col 2); clear is_root (col 0) so value depends only on board symmetry
    ent_s[..., 0] = 0.0
    ent_s[..., 1] = ent[..., 2]
    ent_s[..., 2] = ent[..., 1]

    glob_s = glob.clone()
    # Swap my/foe counts & stats: (2<->3), (4<->5), (6<->7), (8<->9), negate power diff (11)
    glob_s[..., 2] = glob[..., 3]
    glob_s[..., 3] = glob[..., 2]
    glob_s[..., 4] = glob[..., 5]
    glob_s[..., 5] = glob[..., 4]
    glob_s[..., 6] = glob[..., 7]
    glob_s[..., 7] = glob[..., 6]
    glob_s[..., 8] = glob[..., 9]
    glob_s[..., 9] = glob[..., 8]
    glob_s[..., 11] = -glob[..., 11]
    return ent_s, pair, glob_s


class HexGraphAttentionBlock(nn.Module):
    """Multi-Head Self-Attention with additive relative Hex-Graph pairwise edge bias."""

    def __init__(self, d_model: int = 128, n_heads: int = 4, d_ff: int = 256, dropout: float = 0.10):
        super().__init__()
        assert d_model % n_heads == 0
        self.d_model = d_model
        self.n_heads = n_heads
        self.d_head = d_model // n_heads

        self.norm1 = nn.LayerNorm(d_model)
        self.qkv = nn.Linear(d_model, d_model * 3)
        self.out_proj = nn.Linear(d_model, d_model)
        self.pair_bias = nn.Sequential(
            nn.Linear(F_PAIR, n_heads * 2),
            nn.GELU(),
            nn.Linear(n_heads * 2, n_heads),
        )
        self.drop = nn.Dropout(dropout)

        self.norm2 = nn.LayerNorm(d_model)
        self.ffn = nn.Sequential(
            nn.Linear(d_model, d_ff),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(d_ff, d_model),
            nn.Dropout(dropout),
        )

    def forward(self, x: torch.Tensor, pair: torch.Tensor, ent_mask: torch.Tensor) -> torch.Tensor:
        # x: [B, N, D], pair: [B, N, N, F_PAIR], ent_mask: [B, N] bool (True = valid entity)
        B, N, D = x.shape
        h = self.norm1(x)
        qkv = self.qkv(h).view(B, N, 3, self.n_heads, self.d_head)
        q = qkv[:, :, 0].transpose(1, 2)  # [B, H, N, dh]
        k = qkv[:, :, 1].transpose(1, 2)
        v = qkv[:, :, 2].transpose(1, 2)

        scale = self.d_head ** -0.5
        attn = torch.matmul(q, k.transpose(-2, -1)) * scale  # [B, H, N, N]
        bias = self.pair_bias(pair).permute(0, 3, 1, 2)  # [B, H, N, N]
        attn = attn + bias

        key_mask = (~ent_mask).unsqueeze(1).unsqueeze(2)  # [B, 1, 1, N]
        attn = attn.masked_fill(key_mask, -1e4)
        attn = torch.softmax(attn, dim=-1)
        attn = self.drop(attn)

        out = torch.matmul(attn, v).transpose(1, 2).contiguous().view(B, N, D)
        x = x + self.drop(self.out_proj(out))
        x = x + self.ffn(self.norm2(x))
        x = x * ent_mask.unsqueeze(-1).to(x.dtype)
        return x


class HexEntityRankerNet(nn.Module):
    """Dual-head Entity Transformer:
      1. Candidate Ranking Head: predicts relative CRN advantages `ΔQ_1..K` for K<=4 candidates.
      2. Perspective-Antisymmetric Value Head: predicts normalized state advantage `V(s) in [-1, 1]`.
    """

    def __init__(self, d_model: int = 128, n_heads: int = 4, n_layers: int = 3, dropout: float = 0.10):
        super().__init__()
        self.d_model = d_model
        self.ent_in = nn.Sequential(
            nn.Linear(F_ENT, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        self.blocks = nn.ModuleList(
            [HexGraphAttentionBlock(d_model=d_model, n_heads=n_heads, d_ff=d_model * 2, dropout=dropout) for _ in range(n_layers)]
        )
        self.glob_in = nn.Sequential(
            nn.Linear(F_GLOBAL, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        self.cand_in = nn.Sequential(
            nn.Linear(F_CAND, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        # Candidate Cross-Attention over Entity Tokens
        self.cand_cross_attn = nn.MultiheadAttention(d_model, n_heads, dropout=dropout, batch_first=True)
        self.cand_head = nn.Sequential(
            nn.Linear(d_model * 4, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(d_model, 1),
        )
        # Perspective-symmetric encoder for raw value (antisymmetrized via 0.5*(v(s)-v(swap(s))))
        self.val_head = nn.Sequential(
            nn.Linear(d_model * 3, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
            nn.Linear(d_model, 1),
        )

    def _encode_board(
        self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        ent_mask = (ent[..., 1] + ent[..., 2]) > 0.5  # [B, N]
        # Ensure at least slot 0 is valid to avoid all-masked softmax NaNs
        ent_mask = ent_mask.clone()
        ent_mask[:, 0] = True

        h = self.ent_in(ent) * ent_mask.unsqueeze(-1).to(ent.dtype)
        for blk in self.blocks:
            h = blk(h, pair, ent_mask)

        ally_m = (ent[..., 1] > 0.5).to(h.dtype).unsqueeze(-1)
        foe_m = (ent[..., 2] > 0.5).to(h.dtype).unsqueeze(-1)
        h_ally = (h * ally_m).sum(dim=1) / ally_m.sum(dim=1).clamp(min=1.0)
        h_foe = (h * foe_m).sum(dim=1) / foe_m.sum(dim=1).clamp(min=1.0)
        h_glob = self.glob_in(glob)
        return h, h_ally, h_foe, h_glob, ent_mask

    def _raw_value(self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor) -> torch.Tensor:
        ent_val = ent.clone()
        ent_val[..., 0] = 0.0  # Value head is strictly root-actor-agnostic for pure perspective antisymmetry!
        _, h_ally, h_foe, h_glob, _ = self._encode_board(ent_val, pair, glob)
        v = self.val_head(torch.cat([h_ally, h_foe, h_glob], dim=-1)).squeeze(-1)
        return v

    def forward(
        self,
        ent: torch.Tensor,
        pair: torch.Tensor,
        cand: torch.Tensor,
        glob: torch.Tensor,
        compute_value: bool = True,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        h, h_ally, h_foe, h_glob, ent_mask = self._encode_board(ent, pair, glob)
        h_root = h[:, 0, :]  # [B, D]
        ctx = torch.cat([h_root, h_ally - h_foe, h_glob], dim=-1)  # [B, 3D]

        c_emb = self.cand_in(cand)  # [B, K, D]
        c_ctx, _ = self.cand_cross_attn(
            c_emb, h, h, key_padding_mask=(~ent_mask), need_weights=False
        )
        c_feat = torch.cat([c_emb + c_ctx, ctx.unsqueeze(1).expand(-1, c_emb.size(1), -1)], dim=-1)  # [B, K, 4D]
        cand_logits = self.cand_head(c_feat).squeeze(-1)  # [B, K]

        if compute_value:
            v_pos = self._raw_value(ent, pair, glob)
            ent_s, pair_s, glob_s = swap_perspective_tensors(ent, pair, glob)
            v_neg = self._raw_value(ent_s, pair_s, glob_s)
            value = torch.tanh(0.5 * (v_pos - v_neg))
        else:
            value = torch.zeros(ent.size(0), device=ent.device, dtype=ent.dtype)
        return cand_logits, value


class Gen76RankerInference:
    """Fast GPU/CPU single-node inference helper for Plan B `rollout_server.py`."""

    def __init__(self, ckpt_path: pathlib.Path, device: Optional[str] = None):
        self.ckpt_path = pathlib.Path(ckpt_path)
        if device is None:
            device = "cuda" if torch.cuda.is_available() else "cpu"
        self.device = torch.device(device)
        ckpt = torch.load(str(self.ckpt_path), map_location=self.device, weights_only=True)
        cfg = ckpt.get("cfg", {})
        self.model = HexEntityRankerNet(
            d_model=int(cfg.get("d_model", 128)),
            n_heads=int(cfg.get("n_heads", 4)),
            n_layers=int(cfg.get("n_layers", 3)),
            dropout=0.0,
        ).to(self.device)
        self.model.load_state_dict(ckpt["state_dict"])
        self.model.eval()
        self.temperature = float(cfg.get("infer_temp", 1.0))
        # One-shot GPU/CUDA kernel warmup so live single-step latency never sees cold-start JIT spike!
        with torch.inference_mode():
            _e = torch.zeros(1, MAX_NN_ENTITIES, F_ENT, dtype=torch.float32, device=self.device)
            _p = torch.zeros(1, MAX_NN_ENTITIES, MAX_NN_ENTITIES, F_PAIR, dtype=torch.float32, device=self.device)
            _c = torch.zeros(1, MAX_NN_CANDS, F_CAND, dtype=torch.float32, device=self.device)
            _g = torch.zeros(1, F_GLOBAL, dtype=torch.float32, device=self.device)
            _ = self.model(_e, _p, _c, _g, compute_value=True)
            if self.device.type == "cuda":
                torch.cuda.synchronize()

    @torch.inference_mode()
    def predict_from_json(
        self, snap_json: str, root_uid: int = 0, mode_macro: bool = False, compute_value: bool = False
    ) -> Dict[str, object]:
        assert rs is not None, "headless_bb_rs extension not available"
        t0 = time.perf_counter()
        ent_v, pair_v, cand_v, glob_v, cands_meta, n_valid = rs.extract_graph_features_json(
            snap_json, root_uid, False, mode_macro
        )
        ent = torch.tensor(ent_v, dtype=torch.float32, device=self.device).view(1, MAX_NN_ENTITIES, F_ENT)
        pair = torch.tensor(pair_v, dtype=torch.float32, device=self.device).view(1, MAX_NN_ENTITIES, MAX_NN_ENTITIES, F_PAIR)
        cand = torch.tensor(cand_v, dtype=torch.float32, device=self.device).view(1, MAX_NN_CANDS, F_CAND)
        glob = torch.tensor(glob_v, dtype=torch.float32, device=self.device).view(1, F_GLOBAL)

        logits, val = self.model(ent, pair, cand, glob, compute_value=compute_value)
        logits_np = logits[0, :n_valid].float().cpu().numpy()
        scaled = logits_np / max(0.25, self.temperature)
        scaled = scaled - float(np.max(scaled))
        probs = np.exp(scaled)
        probs = probs / max(1e-9, float(np.sum(probs)))
        dt_ms = (time.perf_counter() - t0) * 1000.0
        return {
            "probs": [float(x) for x in probs],
            "logits": [float(x) for x in logits_np],
            "value": float(val[0].item()),
            "n_valid": int(n_valid),
            "cands_meta": cands_meta,
            "infer_ms": dt_ms,
        }
