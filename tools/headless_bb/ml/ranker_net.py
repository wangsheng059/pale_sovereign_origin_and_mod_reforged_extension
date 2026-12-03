"""Phase D.1 / Gen 77 v2.1: Hex-Graph Entity + Corpse + Terrain Transformer
Candidate-Ranking (with Set-Attention & Action-Kind Embeddings) & Exact Antisymmetric Value Network.

Architecture:
  - Strictly public observations (only visible entities/corpses/terrain from `headless_bb_rs`).
  - Relative Hex-Graph Edge Attention Bias via fused `F.scaled_dot_product_attention`.
  - Pre-LN Cross-Attention + Set-Attention Candidate Ranking Head scoring K<=6 legal candidates by relative CRN ΔQ.
  - Structurally Perspective-Antisymmetric Value Head: `V(s) = tanh(0.5 * (f_v(s) - f_v(swap(s))))`
    computed in a single batched `[s; swap(s)]` pass, guaranteeing `|V(s) + V(swap(s))| < 1e-5` by construction!
"""
from __future__ import annotations

import pathlib
import time
from typing import Dict, List, Optional, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

if torch.cuda.is_available():
    torch.backends.cuda.matmul.allow_tf32 = True
    torch.backends.cudnn.allow_tf32 = True
    try:
        torch.set_float32_matmul_precision("high")
    except Exception:
        pass

try:
    import headless_bb_rs as rs
except ImportError:
    rs = None


MAX_NN_ENTITIES = 40
F_ENT = 40
F_PAIR = 8
MAX_NN_CANDS = 6
F_CAND = 24
F_GLOBAL = 16


def swap_perspective_tensors(
    ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    """Deterministic perspective flip (Side 0 <-> Side 1) for exact antisymmetric value head.
    Corpse tokens (col 36) and High-Ground/Chokepoint terrain tokens (col 37) are side-neutral
    and invariant under swap, preserving mathematical `|V(s) + V(swap(s))| == 0.0`!
    """
    ent_s = ent.clone()
    ent_s[..., 0] = 0.0
    ent_s[..., 1] = ent[..., 2]
    ent_s[..., 2] = ent[..., 1]

    glob_s = glob.clone()
    glob_s[..., 2] = glob[..., 3]
    glob_s[..., 3] = glob[..., 2]
    glob_s[..., 4] = glob[..., 5]
    glob_s[..., 5] = glob[..., 4]
    glob_s[..., 6] = glob[..., 7]
    glob_s[..., 7] = glob[..., 6]
    glob_s[..., 8] = glob[..., 9]
    glob_s[..., 9] = glob[..., 8]
    glob_s[..., 11] = -glob[..., 11]
    if glob.size(-1) >= 16:
        glob_s[..., 13] = 0.0
        glob_s[..., 14] = glob[..., 15]
        glob_s[..., 15] = glob[..., 14]
    return ent_s, pair, glob_s


class HexGraphAttentionBlock(nn.Module):
    """Multi-Head Self-Attention with additive relative Hex-Graph pairwise edge bias (fused SDPA)."""

    def __init__(self, d_model: int = 192, n_heads: int = 6, d_ff: int = 384, dropout: float = 0.08):
        super().__init__()
        assert d_model % n_heads == 0
        self.d_model = d_model
        self.n_heads = n_heads
        self.d_head = d_model // n_heads
        self.dropout_p = float(dropout)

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
        B, N, D = x.shape
        h = self.norm1(x)
        qkv = self.qkv(h).view(B, N, 3, self.n_heads, self.d_head)
        q = qkv[:, :, 0].transpose(1, 2)  # [B, H, N, dh]
        k = qkv[:, :, 1].transpose(1, 2)
        v = qkv[:, :, 2].transpose(1, 2)

        bias = self.pair_bias(pair).permute(0, 3, 1, 2)  # [B, H, N, N]
        key_mask = (~ent_mask).unsqueeze(1).unsqueeze(2)  # [B, 1, 1, N]
        attn_bias = bias.masked_fill(key_mask, -1e4)

        out = F.scaled_dot_product_attention(
            q, k, v, attn_mask=attn_bias, dropout_p=(self.dropout_p if self.training else 0.0)
        )
        out = out.transpose(1, 2).contiguous().view(B, N, D)
        x = x + self.drop(self.out_proj(out))
        x = x + self.ffn(self.norm2(x))
        x = x * ent_mask.unsqueeze(-1).to(x.dtype)
        return x


class HexEntityRankerNet(nn.Module):
    """Dual-head Entity + Corpse + Terrain Transformer (Gen 77 v2.1, backward-compatible with v1):
      1. Candidate Ranking Head: predicts relative CRN advantages `ΔQ_1..K` for K<=6 candidates
         with action-kind embeddings + Pre-LN board cross-attention + Set-Attention across candidates.
      2. Perspective-Antisymmetric Value Head: predicts normalized state advantage `V(s) in [-1, 1]`.
    """

    def __init__(
        self,
        d_model: int = 192,
        n_heads: int = 6,
        n_layers: int = 3,
        dropout: float = 0.08,
        f_ent: int = F_ENT,
        f_cand: int = F_CAND,
        f_global: int = F_GLOBAL,
        use_v2_head: bool = False,
    ):
        super().__init__()
        self.d_model = d_model
        self.f_ent = f_ent
        self.f_cand = f_cand
        self.f_global = f_global
        self.use_v2_head = bool(use_v2_head)

        self.ent_in = nn.Sequential(
            nn.Linear(f_ent, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        self.blocks = nn.ModuleList(
            [HexGraphAttentionBlock(d_model=d_model, n_heads=n_heads, d_ff=d_model * 2, dropout=dropout) for _ in range(n_layers)]
        )
        self.glob_in = nn.Sequential(
            nn.Linear(f_global, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        self.cand_in = nn.Sequential(
            nn.Linear(f_cand, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        self.cand_cross_attn = nn.MultiheadAttention(d_model, n_heads, dropout=dropout, batch_first=True)
        if self.use_v2_head:
            self.kind_emb = nn.Embedding(33, d_model)
            self.cand_norm_q = nn.LayerNorm(d_model)
            self.cand_norm_kv = nn.LayerNorm(d_model)
            self.cand_self_norm1 = nn.LayerNorm(d_model)
            self.cand_self_attn = nn.MultiheadAttention(d_model, n_heads, dropout=dropout, batch_first=True)
            self.cand_self_norm2 = nn.LayerNorm(d_model)
            self.cand_self_ffn = nn.Sequential(
                nn.Linear(d_model, d_model * 2),
                nn.GELU(),
                nn.Dropout(dropout),
                nn.Linear(d_model * 2, d_model),
                nn.Dropout(dropout),
            )
        self.cand_head = nn.Sequential(
            nn.Linear(d_model * 4, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(d_model, 1),
        )
        self.val_head = nn.Sequential(
            nn.Linear(d_model * 3, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
            nn.Linear(d_model, 1),
        )

    def _encode_board(
        self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        if ent.size(-1) >= 38:
            ent_mask = (ent[..., 1] + ent[..., 2] + ent[..., 36] + ent[..., 37]) > 0.5
        else:
            ent_mask = (ent[..., 1] + ent[..., 2]) > 0.5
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

    def forward(
        self,
        ent: torch.Tensor,
        pair: torch.Tensor,
        cand: torch.Tensor,
        glob: torch.Tensor,
        compute_value: bool = True,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        # Outlier-proof input sanitization (protects against extreme Geist rdef=999 or overheal spikes)
        ent_c = ent.clamp(-3.0, 3.0)
        cand_c = cand.clamp(-3.0, 3.0)
        glob_c = glob.clamp(-3.0, 3.0)

        h, h_ally, h_foe, h_glob, ent_mask = self._encode_board(ent_c, pair, glob_c)
        h_root = h[:, 0, :]  # [B, D]
        ctx = torch.cat([h_root, h_ally - h_foe, h_glob], dim=-1)  # [B, 3D]

        c_emb = self.cand_in(cand_c)  # [B, K, D]
        if self.use_v2_head:
            if cand_c.size(-1) >= 24:
                kind_idx = (cand_c[..., 23] * 32.0).round().long().clamp(0, 32)
                c_emb = c_emb + self.kind_emb(kind_idx)
            h_kv = self.cand_norm_kv(h)
            c_ctx, _ = self.cand_cross_attn(
                self.cand_norm_q(c_emb), h_kv, h_kv, key_padding_mask=(~ent_mask), need_weights=False
            )
            c_h = c_emb + c_ctx
            # Set-Attention across valid candidates (direct candidate-to-candidate comparison!)
            cand_valid = (cand_c[..., 12] > 0.5).clone()
            cand_valid[:, 0] = True
            c_sn = self.cand_self_norm1(c_h)
            c_sa, _ = self.cand_self_attn(
                c_sn, c_sn, c_sn, key_padding_mask=(~cand_valid), need_weights=False
            )
            c_h = c_h + c_sa
            c_h = c_h + self.cand_self_ffn(self.cand_self_norm2(c_h))
            c_feat = torch.cat([c_h, ctx.unsqueeze(1).expand(-1, c_h.size(1), -1)], dim=-1)
        else:
            c_ctx, _ = self.cand_cross_attn(
                c_emb, h, h, key_padding_mask=(~ent_mask), need_weights=False
            )
            c_feat = torch.cat([c_emb + c_ctx, ctx.unsqueeze(1).expand(-1, c_emb.size(1), -1)], dim=-1)

        cand_logits = self.cand_head(c_feat).squeeze(-1)  # [B, K]

        if compute_value:
            ent_val = ent_c.clone()
            ent_val[..., 0] = 0.0
            glob_val = glob_c.clone()
            if glob_val.size(-1) >= 16:
                glob_val[..., 13] = 0.0
            ent_s, pair_s, glob_s = swap_perspective_tensors(ent_val, pair, glob_val)
            ent_both = torch.cat([ent_val, ent_s], dim=0)
            pair_both = torch.cat([pair, pair_s], dim=0)
            glob_both = torch.cat([glob_val, glob_s], dim=0)
            _, h_ally_b, h_foe_b, h_glob_b, _ = self._encode_board(ent_both, pair_both, glob_both)
            v_both = self.val_head(torch.cat([h_ally_b, h_foe_b, h_glob_b], dim=-1)).squeeze(-1)
            v_pos, v_neg = v_both.chunk(2, dim=0)
            value = torch.tanh(0.5 * (v_pos - v_neg))
        else:
            value = torch.zeros(ent.size(0), device=ent.device, dtype=ent.dtype)
        return cand_logits, value


class Gen76RankerInference:
    """Fast GPU/CPU single-node inference helper for Plan B `rollout_server.py` (supports v1 & Gen 77 v2/v2.1!)."""

    def __init__(self, ckpt_path: pathlib.Path, device: Optional[str] = None):
        self.ckpt_path = pathlib.Path(ckpt_path)
        if device is None:
            device = "cuda" if torch.cuda.is_available() else "cpu"
        self.device = torch.device(device)
        ckpt = torch.load(str(self.ckpt_path), map_location=self.device, weights_only=True)
        cfg = ckpt.get("cfg", {})
        self.f_ent = int(cfg.get("f_ent", 36))
        self.f_cand = int(cfg.get("f_cand", 20))
        self.f_global = int(cfg.get("f_global", 12))
        self.max_ent = int(cfg.get("max_ent", 32))
        self.max_cands = int(cfg.get("max_cands", 4))
        self.use_v2_head = bool(cfg.get("use_v2_head", False))
        self.supports_atomic_v2 = bool(cfg.get("version", 1) >= 2 and self.max_cands >= 6)
        self.model = HexEntityRankerNet(
            d_model=int(cfg.get("d_model", 128)),
            n_heads=int(cfg.get("n_heads", 4)),
            n_layers=int(cfg.get("n_layers", 3)),
            dropout=0.0,
            f_ent=self.f_ent,
            f_cand=self.f_cand,
            f_global=self.f_global,
            use_v2_head=self.use_v2_head,
        ).to(self.device)
        self.model.load_state_dict(ckpt["state_dict"])
        self.model.eval()
        self.temperature = float(cfg.get("infer_temp", 1.0))
        self._has_bytes_api = rs is not None and hasattr(rs, "extract_graph_features_bytes")
        # One-shot GPU/CUDA kernel warmup so live single-step latency never sees cold-start JIT spike!
        with torch.inference_mode():
            _e = torch.zeros(1, self.max_ent, self.f_ent, dtype=torch.float32, device=self.device)
            _p = torch.zeros(1, self.max_ent, self.max_ent, F_PAIR, dtype=torch.float32, device=self.device)
            _c = torch.zeros(1, self.max_cands, self.f_cand, dtype=torch.float32, device=self.device)
            _g = torch.zeros(1, self.f_global, dtype=torch.float32, device=self.device)
            _ = self.model(_e, _p, _c, _g, compute_value=True)
            if self.device.type == "cuda":
                torch.cuda.synchronize()

    @torch.inference_mode()
    def predict_from_json(
        self, snap_json: str, root_uid: int = 0, mode_macro: bool = False, compute_value: bool = False
    ) -> Dict[str, object]:
        assert rs is not None, "headless_bb_rs extension not available"
        t0 = time.perf_counter()
        rs_n = int(rs.MAX_NN_ENTITIES)
        rs_fe = int(rs.F_ENT)
        rs_k = int(rs.MAX_NN_CANDS)
        rs_fc = int(rs.F_CAND)
        rs_fg = int(rs.F_GLOBAL)

        if self._has_bytes_api:
            eb, pb, cb, gb, cands_meta, n_valid = rs.extract_graph_features_bytes(
                snap_json, root_uid, False, mode_macro
            )
            ent = torch.from_numpy(np.frombuffer(eb, dtype=np.float32).reshape(1, rs_n, rs_fe).copy()).to(self.device, non_blocking=True)
            pair = torch.from_numpy(np.frombuffer(pb, dtype=np.float32).reshape(1, rs_n, rs_n, F_PAIR).copy()).to(self.device, non_blocking=True)
            cand = torch.from_numpy(np.frombuffer(cb, dtype=np.float32).reshape(1, rs_k, rs_fc).copy()).to(self.device, non_blocking=True)
            glob = torch.from_numpy(np.frombuffer(gb, dtype=np.float32).reshape(1, rs_fg).copy()).to(self.device, non_blocking=True)
        else:
            ent_v, pair_v, cand_v, glob_v, cands_meta, n_valid = rs.extract_graph_features_json(
                snap_json, root_uid, False, mode_macro
            )
            ent = torch.tensor(ent_v, dtype=torch.float32, device=self.device).view(1, rs_n, rs_fe)
            pair = torch.tensor(pair_v, dtype=torch.float32, device=self.device).view(1, rs_n, rs_n, F_PAIR)
            cand = torch.tensor(cand_v, dtype=torch.float32, device=self.device).view(1, rs_k, rs_fc)
            glob = torch.tensor(glob_v, dtype=torch.float32, device=self.device).view(1, rs_fg)

        if self.max_ent < rs_n or self.f_ent < rs_fe:
            ent = ent[:, : self.max_ent, : self.f_ent].contiguous()
            pair = pair[:, : self.max_ent, : self.max_ent, :].contiguous()
        if self.max_cands < rs_k or self.f_cand < rs_fc:
            cand = cand[:, : self.max_cands, : self.f_cand].contiguous()
        if self.f_global < rs_fg:
            glob = glob[:, : self.f_global].contiguous()

        use_n = min(int(n_valid), self.max_cands)
        logits, val = self.model(ent, pair, cand, glob, compute_value=compute_value)
        logits_np = logits[0, :use_n].float().cpu().numpy()
        scaled = logits_np / max(0.25, self.temperature)
        scaled = scaled - float(np.max(scaled))
        probs = np.exp(scaled)
        probs = probs / max(1e-9, float(np.sum(probs)))
        dt_ms = (time.perf_counter() - t0) * 1000.0
        return {
            "probs": [float(x) for x in probs],
            "logits": [float(x) for x in logits_np],
            "value": float(val[0].item()),
            "n_valid": int(use_n),
            "cands_meta": cands_meta,
            "infer_ms": dt_ms,
        }
