"""Gen 78 v3: Hex-Graph Entity + Corpse + Terrain Transformer with Target Token Gather,
Dynamic Token Length `N` (1..=64) ONNX Export, and Exact Perspective-Antisymmetric Value Head.

Backward-compatible with Gen 76 (v1) and Gen 77 (v2.1) checkpoints while adding v3:
  - 64-Token balanced two-sided graph (`MAX_NN_ENTITIES=64`, dynamic `N` at ONNX inference).
  - Target Token Gather: gathers `h[target_slot]` directly from graph-encoded board tokens (actors OR corpses)
    and injects into both candidate interaction layers and final candidate scoring head (`F_CAND=32`).
  - Lightweight 2.0M-3.5M param budget (`d_model=256, n_heads=8, n_layers=3` -> ~3.1M params).
  - Pure ONNX-friendly attention (`MatMul + Add + Softmax + MatMul`) for zero-overhead CUDA/CPU EP dynamic-`N` export.
  - Structurally Perspective-Antisymmetric Value Head: `V(s) = tanh(0.5 * (f_v(s) - f_v(swap(s))))`,
    guaranteeing `|V(s) + V(swap(s))| == 0.0` by construction!
"""
from __future__ import annotations

import json
import math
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

import sys
_HBB_DIR = str(pathlib.Path(__file__).resolve().parents[1])
if _HBB_DIR not in sys.path:
    sys.path.insert(0, _HBB_DIR)

try:
    import headless_bb_rs as rs
except ImportError:
    rs = None


MAX_NN_ENTITIES = 64
F_ENT_LEGACY = 40
F_ENT = int(getattr(rs, "F_ENT", 68)) if rs is not None else 68
F_PAIR = 8
MAX_NN_CANDS = int(getattr(rs, "MAX_NN_CANDS", 32)) if rs is not None else 32
F_CAND = int(getattr(rs, "F_CAND", 36)) if rs is not None else 36
F_GLOBAL = 16
VALUE_SCALE = float(getattr(rs, "VALUE_SCALE_G82", 175.0)) if rs is not None else 175.0


def swap_perspective_tensors(
    ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    """Deterministic perspective flip (Side 0 <-> Side 1) for exact antisymmetric value head.
    Corpse tokens (col 36) and High-Ground/Chokepoint terrain tokens (col 37) are side-neutral
    and invariant under swap, preserving mathematical `|V(s) + V(swap(s))| == 0.0`!
    ONNX-safe implementation using `torch.cat` / `torch.stack` without in-place slice mutation.
    """
    zero_root = torch.zeros_like(ent[..., :1])
    ally_col = ent[..., 1:2]
    foe_col = ent[..., 2:3]
    ent_rest = ent[..., 3:]
    ent_s = torch.cat([zero_root, foe_col, ally_col, ent_rest], dim=-1)

    g_head = glob[..., 0:2]
    g_alive = torch.cat([glob[..., 3:4], glob[..., 2:3]], dim=-1)
    g_rng = torch.cat([glob[..., 5:6], glob[..., 4:5]], dim=-1)
    g_hp = torch.cat([glob[..., 7:8], glob[..., 6:7]], dim=-1)
    g_arm = torch.cat([glob[..., 9:10], glob[..., 8:9]], dim=-1)
    g_mfd = glob[..., 10:11]
    g_diff = -glob[..., 11:12]
    if glob.size(-1) >= 16:
        g_corp = glob[..., 12:13]
        g_oath = torch.zeros_like(glob[..., 13:14])
        g_hg = torch.cat([glob[..., 15:16], glob[..., 14:15]], dim=-1)
        glob_s = torch.cat([g_head, g_alive, g_rng, g_hp, g_arm, g_mfd, g_diff, g_corp, g_oath, g_hg], dim=-1)
    else:
        glob_s = torch.cat([g_head, g_alive, g_rng, g_hp, g_arm, g_mfd, g_diff], dim=-1)
    return ent_s, pair, glob_s


class OnnxFriendlyMHA(nn.Module):
    """Pure MatMul+Softmax Multi-Head Attention with additive float key mask (100% dynamic-N ONNX friendly!)."""

    def __init__(self, d_model: int, n_heads: int, dropout: float = 0.08):
        super().__init__()
        assert d_model % n_heads == 0
        self.d_model = d_model
        self.n_heads = n_heads
        self.d_head = d_model // n_heads
        self.scale = 1.0 / math.sqrt(self.d_head)
        self.q_proj = nn.Linear(d_model, d_model)
        self.k_proj = nn.Linear(d_model, d_model)
        self.v_proj = nn.Linear(d_model, d_model)
        self.out_proj = nn.Linear(d_model, d_model)
        self.drop = nn.Dropout(dropout)

    def forward(
        self,
        query: torch.Tensor,
        key: torch.Tensor,
        value: torch.Tensor,
        key_valid_mask: torch.Tensor,
    ) -> torch.Tensor:
        # query: [B, Lq, D], key/value: [B, Lk, D], key_valid_mask: [B, Lk] (bool or float 0/1)
        B, Lq, D = query.shape
        Lk = key.size(1)
        q = self.q_proj(query).view(B, Lq, self.n_heads, self.d_head).transpose(1, 2)
        k = self.k_proj(key).view(B, Lk, self.n_heads, self.d_head).transpose(1, 2)
        v = self.v_proj(value).view(B, Lk, self.n_heads, self.d_head).transpose(1, 2)

        scores = torch.matmul(q, k.transpose(-2, -1)) * self.scale  # [B, H, Lq, Lk]
        inv_mask = (1.0 - key_valid_mask.to(scores.dtype)).unsqueeze(1).unsqueeze(2)  # [B, 1, 1, Lk]
        scores = scores + inv_mask * (-1e4)
        attn = F.softmax(scores, dim=-1)
        attn = self.drop(attn)
        out = torch.matmul(attn, v).transpose(1, 2).contiguous().view(B, Lq, D)
        return self.out_proj(out)


class HexGraphAttentionBlock(nn.Module):
    """Multi-Head Self-Attention with additive relative Hex-Graph pairwise edge bias (ONNX dynamic-N safe!)."""

    def __init__(
        self,
        d_model: int = 192,
        n_heads: int = 6,
        d_ff: int = 384,
        dropout: float = 0.08,
        use_external_bias: bool = False,
    ):
        super().__init__()
        assert d_model % n_heads == 0
        self.d_model = d_model
        self.n_heads = n_heads
        self.d_head = d_model // n_heads
        self.scale = 1.0 / math.sqrt(self.d_head)
        self.dropout_p = float(dropout)
        self.use_external_bias = bool(use_external_bias)

        self.norm1 = nn.LayerNorm(d_model)
        self.qkv = nn.Linear(d_model, d_model * 3)
        self.out_proj = nn.Linear(d_model, d_model)
        if not self.use_external_bias:
            self.pair_bias = nn.Sequential(
                nn.Linear(F_PAIR, n_heads * 2),
                nn.GELU(),
                nn.Linear(n_heads * 2, n_heads),
            )
            self.bias_scale = None
        else:
            self.pair_bias = None
            self.bias_scale = None
        self.attn_drop = nn.Dropout(dropout)
        self.drop = nn.Dropout(dropout)

        self.norm2 = nn.LayerNorm(d_model)
        self.ffn = nn.Sequential(
            nn.Linear(d_model, d_ff),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(d_ff, d_model),
            nn.Dropout(dropout),
        )

    def forward(
        self,
        x: torch.Tensor,
        pair: torch.Tensor,
        ent_mask_f: torch.Tensor,
        precomputed_bias: Optional[torch.Tensor] = None,
    ) -> torch.Tensor:
        B, N, D = x.shape
        h = self.norm1(x)
        qkv = self.qkv(h).view(B, N, 3, self.n_heads, self.d_head)
        q = qkv[:, :, 0].transpose(1, 2)  # [B, H, N, dh]
        k = qkv[:, :, 1].transpose(1, 2)
        v = qkv[:, :, 2].transpose(1, 2)

        if precomputed_bias is not None:
            # Pre-fused `[B, H, N, N]` hex-edge bias + `-500` key mask computed ONCE across all layers (zero redundant N^2 ops!)
            scores = torch.matmul(q * self.scale, k.transpose(-2, -1)) + precomputed_bias
        else:
            bias = self.pair_bias(pair).permute(0, 3, 1, 2)  # [B, H, N, N]
            inv_key = (1.0 - ent_mask_f).unsqueeze(1).unsqueeze(2)  # [B, 1, 1, N]
            # Scale Q BEFORE matmul and use FP16-safe mask (-500.0) so BF16-trained weights never overflow TensorRT FP16 (max 65504)!
            scores = torch.matmul(q * self.scale, k.transpose(-2, -1)) + bias + inv_key * (-500.0)
        attn = F.softmax(scores, dim=-1)
        attn = self.attn_drop(attn)
        out = torch.matmul(attn, v).transpose(1, 2).contiguous().view(B, N, D)

        x = x + self.drop(self.out_proj(out))
        x = x + self.ffn(self.norm2(x))
        x = x * ent_mask_f.unsqueeze(-1)
        return x


class HexEntityRankerNet(nn.Module):
    """Dual-head Entity + Corpse + Terrain Transformer (v1 / v2.1 / Gen 78 v3 Target Token Gather):
      1. Candidate Ranking Head: scores K<=6 legal candidates by relative CRN ΔQ.
         In v3, explicitly Gathers graph-encoded target representation `h[target_slot]` (for both actor
         and corpse targets!) and fuses it into candidate interaction + scoring head.
      2. Perspective-Antisymmetric Value Head: predicts normalized state advantage `V(s) in [-1, 1]`.
    """

    def __init__(
        self,
        d_model: int = 256,
        n_heads: int = 8,
        n_layers: int = 3,
        dropout: float = 0.08,
        f_ent: int = F_ENT,
        f_cand: int = F_CAND,
        f_global: int = F_GLOBAL,
        use_v2_head: bool = False,
        use_v3_head: bool = False,
    ):
        super().__init__()
        self.d_model = d_model
        self.n_heads = n_heads
        self.n_layers = n_layers
        self.f_ent = f_ent
        self.f_cand = f_cand
        self.f_global = f_global
        self.use_v3_head = bool(use_v3_head)
        self.use_v2_head = bool(use_v2_head) and not self.use_v3_head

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

        if self.use_v3_head:
            self.kind_emb = nn.Embedding(36, d_model)
            self.tgt_in_proj = nn.Sequential(
                nn.Linear(d_model, d_model),
                nn.LayerNorm(d_model),
                nn.GELU(),
            )
            self.cand_norm_q = nn.LayerNorm(d_model)
            self.cand_norm_kv = nn.LayerNorm(d_model)
            self.cand_cross_attn_v3 = OnnxFriendlyMHA(d_model, n_heads, dropout=dropout)
            self.cand_self_norm1 = nn.LayerNorm(d_model)
            self.cand_self_attn_v3 = OnnxFriendlyMHA(d_model, n_heads, dropout=dropout)
            self.cand_self_norm2 = nn.LayerNorm(d_model)
            self.cand_self_ffn = nn.Sequential(
                nn.Linear(d_model, d_model * 2),
                nn.GELU(),
                nn.Dropout(dropout),
                nn.Linear(d_model * 2, d_model),
                nn.Dropout(dropout),
            )
            # [c_h, h_tgt, h_root, h_ally - h_foe, h_glob] => 5 * D
            self.cand_head = nn.Sequential(
                nn.Linear(d_model * 5, d_model),
                nn.LayerNorm(d_model),
                nn.GELU(),
                nn.Dropout(dropout),
                nn.Linear(d_model, 1),
            )
        else:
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
            raw_m = ((ent[..., 1] + ent[..., 2] + ent[..., 36] + ent[..., 37]) > 0.5).to(ent.dtype)
        else:
            raw_m = ((ent[..., 1] + ent[..., 2]) > 0.5).to(ent.dtype)
        # Ensure slot 0 is always active without in-place slice mutation (ONNX-safe!)
        slot0 = torch.ones_like(raw_m[:, :1])
        ent_mask_f = torch.cat([slot0, raw_m[:, 1:]], dim=1)

        h = self.ent_in(ent) * ent_mask_f.unsqueeze(-1)
        for blk in self.blocks:
            h = blk(h, pair, ent_mask_f)

        ally_m = (ent[..., 1] > 0.5).to(h.dtype).unsqueeze(-1)
        foe_m = (ent[..., 2] > 0.5).to(h.dtype).unsqueeze(-1)
        h_ally = (h * ally_m).sum(dim=1) / ally_m.sum(dim=1).clamp(min=1.0)
        h_foe = (h * foe_m).sum(dim=1) / foe_m.sum(dim=1).clamp(min=1.0)
        h_glob = self.glob_in(glob)
        return h, h_ally, h_foe, h_glob, ent_mask_f

    def forward_value_only(
        self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
    ) -> torch.Tensor:
        """Exact perspective-antisymmetric value pass: `|V(s) + V(swap(s))| == 0.0`."""
        ent_c = ent.clamp(-3.0, 3.0)
        glob_c = glob.clamp(-3.0, 3.0)
        # Zero root indicator & oath without in-place ops (ONNX-safe!)
        ent_val = torch.cat([torch.zeros_like(ent_c[..., :1]), ent_c[..., 1:]], dim=-1)
        if glob_c.size(-1) >= 16:
            glob_val = torch.cat([glob_c[..., :13], torch.zeros_like(glob_c[..., 13:14]), glob_c[..., 14:]], dim=-1)
        else:
            glob_val = glob_c
        ent_s, pair_s, glob_s = swap_perspective_tensors(ent_val, pair, glob_val)
        ent_both = torch.cat([ent_val, ent_s], dim=0)
        pair_both = torch.cat([pair, pair_s], dim=0)
        glob_both = torch.cat([glob_val, glob_s], dim=0)
        _, h_ally_b, h_foe_b, h_glob_b, _ = self._encode_board(ent_both, pair_both, glob_both)
        v_both = self.val_head(torch.cat([h_ally_b, h_foe_b, h_glob_b], dim=-1)).squeeze(-1)
        v_pos, v_neg = v_both.chunk(2, dim=0)
        return torch.tanh(0.5 * (v_pos - v_neg))

    def forward(
        self,
        ent: torch.Tensor,
        pair: torch.Tensor,
        cand: torch.Tensor,
        glob: torch.Tensor,
        compute_value: bool = True,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        ent_c = ent.clamp(-3.0, 3.0)
        cand_c = cand.clamp(-3.0, 3.0)
        glob_c = glob.clamp(-3.0, 3.0)

        h, h_ally, h_foe, h_glob, ent_mask_f = self._encode_board(ent_c, pair, glob_c)
        h_root = h[:, 0, :]  # [B, D]
        ctx = torch.cat([h_root, h_ally - h_foe, h_glob], dim=-1)  # [B, 3D]

        c_emb = self.cand_in(cand_c)  # [B, K, D]
        if self.use_v3_head:
            # 1. Action-Kind Embedding (0..35)
            kind_idx = (cand_c[..., 23] * 36.0).round().long().clamp(0, 35)
            c_emb = c_emb + self.kind_emb(kind_idx)

            # 2. Target Token Gather directly from graph-encoded board tokens `h: [B, N, D]`!
            # Compute dynamic upper bound `N - 1` from tensor shape (zero constant baking in ONNX trace!)
            max_slot = torch.sum(torch.ones_like(ent_c[0, :, 0], dtype=torch.long)) - 1
            tgt_slot = (cand_c[..., 24] * 64.0).round().long().clamp(min=0)
            tgt_slot = torch.minimum(tgt_slot, max_slot)
            has_tgt = (cand_c[..., 25] > 0.5).to(h.dtype).unsqueeze(-1)  # [B, K, 1]
            h_tgt = torch.gather(h, 1, tgt_slot.unsqueeze(-1).expand(-1, -1, self.d_model)) * has_tgt
            c_emb = c_emb + self.tgt_in_proj(h_tgt)

            # 3. Board Cross-Attention + Candidate Set-Attention (ONNX-friendly pure MatMul+Softmax!)
            h_kv = self.cand_norm_kv(h)
            c_ctx = self.cand_cross_attn_v3(self.cand_norm_q(c_emb), h_kv, h_kv, ent_mask_f)
            c_h = c_emb + c_ctx

            cand_raw = (cand_c[..., 12] > 0.5).to(c_h.dtype)
            cand_valid_f = torch.cat([torch.ones_like(cand_raw[:, :1]), cand_raw[:, 1:]], dim=1)
            c_sn = self.cand_self_norm1(c_h)
            c_h = c_h + self.cand_self_attn_v3(c_sn, c_sn, c_sn, cand_valid_f)
            c_h = c_h + self.cand_self_ffn(self.cand_self_norm2(c_h))

            # 4. Final scoring head with explicit gathered target token representation `[c_h, h_tgt, ctx]`!
            ctx_exp = ctx.unsqueeze(1).expand(-1, c_h.size(1), -1)
            c_feat = torch.cat([c_h, h_tgt, ctx_exp], dim=-1)
        elif self.use_v2_head:
            ent_mask = ent_mask_f > 0.5
            if cand_c.size(-1) >= 24:
                kind_idx = (cand_c[..., 23] * 32.0).round().long().clamp(0, 32)
                c_emb = c_emb + self.kind_emb(kind_idx)
            h_kv = self.cand_norm_kv(h)
            c_ctx, _ = self.cand_cross_attn(
                self.cand_norm_q(c_emb), h_kv, h_kv, key_padding_mask=(~ent_mask), need_weights=False
            )
            c_h = c_emb + c_ctx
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
            ent_mask = ent_mask_f > 0.5
            c_ctx, _ = self.cand_cross_attn(
                c_emb, h, h, key_padding_mask=(~ent_mask), need_weights=False
            )
            c_feat = torch.cat([c_emb + c_ctx, ctx.unsqueeze(1).expand(-1, c_emb.size(1), -1)], dim=-1)

        cand_logits = self.cand_head(c_feat).squeeze(-1)  # [B, K]

        if compute_value:
            value = self.forward_value_only(ent_c, pair, glob_c)
        else:
            value = torch.zeros(ent.size(0), device=ent.device, dtype=ent.dtype)
        return cand_logits, value


class _OnnxPolicyWrapper(nn.Module):
    def __init__(self, model: HexEntityRankerNet):
        super().__init__()
        self.model = model

    def forward(
        self, ent: torch.Tensor, pair: torch.Tensor, cand: torch.Tensor, glob: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        logits, val = self.model(ent, pair, cand, glob, compute_value=False)
        return logits, val


class _OnnxValueWrapper(nn.Module):
    def __init__(self, model: HexEntityRankerNet):
        super().__init__()
        self.model = model

    def forward(self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor) -> torch.Tensor:
        return self.model.forward_value_only(ent, pair, glob)


def export_v3_to_onnx(
    model: HexEntityRankerNet,
    policy_onnx_path: pathlib.Path,
    value_onnx_path: pathlib.Path,
    opset: int = 17,
) -> Dict[str, object]:
    """Export frozen Gen 78 v3 model to dynamic-N ONNX (Policy + standalone antisymmetric Value) and verify parity."""
    model_cpu = model.eval().cpu()
    policy_onnx_path = pathlib.Path(policy_onnx_path)
    value_onnx_path = pathlib.Path(value_onnx_path)
    policy_onnx_path.parent.mkdir(parents=True, exist_ok=True)
    value_onnx_path.parent.mkdir(parents=True, exist_ok=True)

    # Dummy dynamic inputs with N=28 (non-square, non-64 to guarantee zero static-64 baking!)
    B0, N0, K0 = 2, 28, MAX_NN_CANDS
    d_ent = torch.zeros(B0, N0, model_cpu.f_ent, dtype=torch.float32)
    d_ent[:, 0, 0] = 1.0
    d_ent[:, :12, 1] = 1.0
    d_ent[:, 12:24, 2] = 1.0
    d_ent[:, 24:26, 36] = 1.0
    d_ent[:, 26:28, 37] = 1.0
    d_pair = torch.randn(B0, N0, N0, F_PAIR, dtype=torch.float32) * 0.2
    d_cand = torch.zeros(B0, K0, model_cpu.f_cand, dtype=torch.float32)
    d_cand[:, :, 12] = 1.0
    d_cand[:, :, 24] = 14.0 / 64.0
    d_cand[:, :, 25] = 1.0
    d_glob = torch.randn(B0, model_cpu.f_global, dtype=torch.float32) * 0.2

    pol_wrap = _OnnxPolicyWrapper(model_cpu).eval()
    val_wrap = _OnnxValueWrapper(model_cpu).eval()

    export_kwargs = dict(
        opset_version=opset,
        do_constant_folding=True,
        dynamo=False,
    )
    with torch.inference_mode():
        torch.onnx.export(
            pol_wrap,
            (d_ent, d_pair, d_cand, d_glob),
            str(policy_onnx_path),
            input_names=["ent", "pair", "cand", "glob"],
            output_names=["logits", "value"],
            dynamic_axes={
                "ent": {0: "batch", 1: "n_ent"},
                "pair": {0: "batch", 1: "n_ent", 2: "n_ent"},
                "cand": {0: "batch", 1: "n_cand"},
                "glob": {0: "batch"},
                "logits": {0: "batch", 1: "n_cand"},
                "value": {0: "batch"},
            },
            **export_kwargs,
        )
        torch.onnx.export(
            val_wrap,
            (d_ent, d_pair, d_glob),
            str(value_onnx_path),
            input_names=["ent", "pair", "glob"],
            output_names=["value"],
            dynamic_axes={
                "ent": {0: "batch", 1: "n_ent"},
                "pair": {0: "batch", 1: "n_ent", 2: "n_ent"},
                "glob": {0: "batch"},
                "value": {0: "batch"},
            },
            **export_kwargs,
        )

    # Verify numerical parity against PyTorch across dynamic token lengths N = 16, 32, 48, 64!
    import onnxruntime as ort

    sess_p = ort.InferenceSession(str(policy_onnx_path), providers=["CPUExecutionProvider"])
    sess_v = ort.InferenceSession(str(value_onnx_path), providers=["CPUExecutionProvider"])
    max_pol_err = 0.0
    max_val_err = 0.0
    max_anti_err = 0.0
    with torch.inference_mode():
        for n_test in (16, 32, 48, 64):
            te = torch.randn(2, n_test, model_cpu.f_ent, dtype=torch.float32) * 0.4
            te[:, :, 0:3] = 0.0
            te[:, 0, 0] = 1.0
            te[:, : n_test // 2, 1] = 1.0
            te[:, n_test // 2 :, 2] = 1.0
            tp = torch.randn(2, n_test, n_test, F_PAIR, dtype=torch.float32) * 0.3
            tc = torch.randn(2, K0, model_cpu.f_cand, dtype=torch.float32) * 0.3
            tc[:, :, 12] = 1.0
            tc[:, :, 23] = 6.0 / 36.0
            tc[:, :, 24] = float(n_test - 2) / 64.0
            tc[:, :, 25] = 1.0
            tg = torch.randn(2, model_cpu.f_global, dtype=torch.float32) * 0.3

            pt_logits, _ = pol_wrap(te, tp, tc, tg)
            pt_val = val_wrap(te, tp, tg)
            ox_logits, _ = sess_p.run(
                None,
                {"ent": te.numpy(), "pair": tp.numpy(), "cand": tc.numpy(), "glob": tg.numpy()},
            )
            (ox_val,) = sess_v.run(None, {"ent": te.numpy(), "pair": tp.numpy(), "glob": tg.numpy()})

            max_pol_err = max(max_pol_err, float(np.max(np.abs(pt_logits.numpy() - ox_logits))))
            max_val_err = max(max_val_err, float(np.max(np.abs(pt_val.numpy() - ox_val))))

            # Antisymmetry audit on ONNX value model!
            te_z = torch.cat([torch.zeros_like(te[..., :1]), te[..., 1:]], dim=-1)
            tg_z = torch.cat([tg[..., :13], torch.zeros_like(tg[..., 13:14]), tg[..., 14:]], dim=-1)
            te_s, tp_s, tg_s = swap_perspective_tensors(te_z, tp, tg_z)
            (ox_val_pos,) = sess_v.run(None, {"ent": te_z.numpy(), "pair": tp.numpy(), "glob": tg_z.numpy()})
            (ox_val_neg,) = sess_v.run(None, {"ent": te_s.numpy(), "pair": tp_s.numpy(), "glob": tg_s.numpy()})
            max_anti_err = max(max_anti_err, float(np.max(np.abs(ox_val_pos + ox_val_neg))))

    return {
        "policy_onnx": str(policy_onnx_path),
        "value_onnx": str(value_onnx_path),
        "policy_mb": round(policy_onnx_path.stat().st_size / (1024 * 1024), 2),
        "value_mb": round(value_onnx_path.stat().st_size / (1024 * 1024), 2),
        "max_policy_err": max_pol_err,
        "max_value_err": max_val_err,
        "max_antisym_err": max_anti_err,
    }


class Gen76RankerInference:
    """Fast GPU/CPU single-node inference helper for Plan B `rollout_server.py` (supports v1, v2.1, and Gen 78 v3 + Rust `ort` ONNX!)."""

    def __init__(
        self,
        ckpt_path: Optional[pathlib.Path] = None,
        device: Optional[str] = None,
        policy_onnx: Optional[pathlib.Path] = None,
        value_onnx: Optional[pathlib.Path] = None,
        prefer_ort: bool = True,
    ):
        self.ckpt_path = pathlib.Path(ckpt_path) if ckpt_path is not None else None
        self.policy_onnx = pathlib.Path(policy_onnx) if policy_onnx is not None else None
        self.value_onnx = pathlib.Path(value_onnx) if value_onnx is not None else None
        self.use_rust_ort = False
        self.ort_info = ""
        self.temperature = 1.0
        self.version = 1
        self.supports_atomic_v2 = False
        self.supports_v3 = False
        self.model = None
        self.device = torch.device(device or ("cuda" if torch.cuda.is_available() else "cpu"))

        # Load metadata/temperature from ckpt if present
        cfg: Dict[str, object] = {}
        ckpt = None
        if self.ckpt_path is not None and self.ckpt_path.exists():
            ckpt = torch.load(str(self.ckpt_path), map_location=self.device, weights_only=True)
            cfg = ckpt.get("cfg", {})
            self.temperature = float(cfg.get("infer_temp", 1.0))
            self.version = int(cfg.get("version", 1))

        # Auto-discover sibling v3 ONNX files if not explicitly provided
        if prefer_ort and self.policy_onnx is None and self.ckpt_path is not None:
            cand_p = self.ckpt_path.parent / "gen78_ranker_v3.onnx"
            cand_v = self.ckpt_path.parent / "gen78_value_v3.onnx"
            if self.version >= 3 and cand_p.exists():
                self.policy_onnx = cand_p
                if cand_v.exists():
                    self.value_onnx = cand_v

        # Try ultra-fast Rust `ort` ONNX backend first (< 2.5 ms dynamic-N CUDA/CPU EP!)
        if prefer_ort and rs is not None and hasattr(rs, "ort_load_models") and self.policy_onnx is not None and self.policy_onnx.exists():
            try:
                dll_path = None
                try:
                    import onnxruntime as _py_ort

                    cand_dll = pathlib.Path(_py_ort.__file__).resolve().parent / "capi" / "onnxruntime.dll"
                    if cand_dll.exists():
                        dll_path = str(cand_dll)
                except Exception:
                    pass
                # Gen 79 4090 Full-GPU FP16 Single-Track: route BOTH Policy & Value to TensorRT EP FP16 (fallback CUDA EP)!
                pol_msg = rs.ort_load_models(str(self.policy_onnx), None, dll_path, True)
                val_msg = ""
                if self.value_onnx is not None and self.value_onnx.exists():
                    val_msg = rs.ort_load_models(None, str(self.value_onnx), dll_path, True)
                self.ort_info = f"{pol_msg} | {val_msg}" if val_msg else pol_msg
                self.use_rust_ort = True
                self.version = max(self.version, 3)
                self.supports_atomic_v2 = True
                self.supports_v3 = True
                self.max_ent = MAX_NN_ENTITIES
                self.max_cands = MAX_NN_CANDS
                self.f_ent = F_ENT
                self.f_cand = F_CAND
                self.f_global = F_GLOBAL
                return
            except Exception as exc:
                self.ort_info = f"ort_fallback_to_pytorch: {exc}"
                self.use_rust_ort = False

        assert ckpt is not None, f"Neither ONNX nor PyTorch checkpoint available: {self.ckpt_path}"
        self.f_ent = int(cfg.get("f_ent", 36))
        self.f_cand = int(cfg.get("f_cand", 20))
        self.f_global = int(cfg.get("f_global", 12))
        self.max_ent = int(cfg.get("max_ent", 32))
        self.max_cands = int(cfg.get("max_cands", 4))
        self.use_v2_head = bool(cfg.get("use_v2_head", False))
        self.use_v3_head = bool(cfg.get("use_v3_head", False))
        self.supports_atomic_v2 = bool(self.version >= 2 and self.max_cands >= 6)
        self.supports_v3 = bool(self.version >= 3 and self.use_v3_head)
        self.model = HexEntityRankerNet(
            d_model=int(cfg.get("d_model", 128)),
            n_heads=int(cfg.get("n_heads", 4)),
            n_layers=int(cfg.get("n_layers", 3)),
            dropout=0.0,
            f_ent=self.f_ent,
            f_cand=self.f_cand,
            f_global=self.f_global,
            use_v2_head=self.use_v2_head,
            use_v3_head=self.use_v3_head,
        ).to(self.device)
        self.model.load_state_dict(ckpt["state_dict"])
        self.model.eval()
        self._has_bytes_api = rs is not None and hasattr(rs, "extract_graph_features_bytes")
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
        if self.use_rust_ort:
            raw = rs.ort_predict_policy_json(snap_json, int(root_uid), bool(mode_macro), float(self.temperature))
            out = json.loads(raw)
            if compute_value and hasattr(rs, "ort_eval_value_json"):
                v, _, _ = rs.ort_eval_value_json(snap_json, False)
                out["value"] = float(v)
            return out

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


# =================================================================================================
# GEN 79 PHASE 3: ~8M DEEP TRUE AFTERSTATE SINGLE-TRACK ARCHITECTURE (d_model=320, H=8, L=6, d_ff=1280)
# =================================================================================================

def reconstruct_pair_from_compact(
    geom: torch.Tensor, los_bits: torch.Tensor, valid_mask: torch.Tensor
) -> torch.Tensor:
    """Bit-exact vectorized PyTorch GPU reconstruction of `[B, N, N, 8]` from compact `(geom[B,N,6], los_bits[B,N,N])`.
    Matches Rust `rebuild_pair_from_compact()` to `< 1e-6` while cutting shard disk/RAM bandwidth 12x!
    """
    # geom: [B, N, 6] int/float -> (x, y, lvl, side, min_r, max_r)
    x = geom[..., 0].to(torch.int32)
    y = geom[..., 1].to(torch.int32)
    lvl = geom[..., 2].to(torch.float32)
    side = geom[..., 3].to(torch.int32)
    min_r = geom[..., 4].to(torch.int32)
    max_r = geom[..., 5].to(torch.int32)

    q = x
    r = y - (x >> 1)
    dq = q.unsqueeze(2) - q.unsqueeze(1)  # [B, N, N]
    dr = r.unsqueeze(2) - r.unsqueeze(1)
    d = (dq.abs() + dr.abs() + (dq + dr).abs()) >> 1  # Exact even-q axial hex distance!

    xi = x.to(torch.float32)
    yi = y.to(torch.float32)
    ch0 = (d.to(torch.float32) / 15.0).clamp(max=1.5)
    ch1 = ((xi.unsqueeze(1) - xi.unsqueeze(2)) / 20.0).clamp(-1.0, 1.0)
    ch2 = ((yi.unsqueeze(1) - yi.unsqueeze(2)) / 20.0).clamp(-1.0, 1.0)
    ch3 = ((lvl.unsqueeze(1) - lvl.unsqueeze(2)) / 3.0).clamp(-1.0, 1.0)
    ch4 = (d == 1).to(torch.float32)
    ch5 = los_bits.to(torch.float32)

    si = side.unsqueeze(2)
    sj = side.unsqueeze(1)
    both_act = (si < 2) & (sj < 2)
    ch6 = torch.where(both_act, torch.where(si == sj, 1.0, -1.0), 0.0)
    ch7 = (both_act & (d >= min_r.unsqueeze(2)) & (d <= max_r.unsqueeze(2))).to(torch.float32)

    pair = torch.stack([ch0, ch1, ch2, ch3, ch4, ch5, ch6, ch7], dim=-1)
    vm = valid_mask.to(torch.float32)
    pair = pair * (vm.unsqueeze(2) * vm.unsqueeze(1)).unsqueeze(-1)
    return pair


ZBIN_V2_MAGIC = 0x5A423831  # "ZB81" (40-dim ent)
ZBIN_V3_MAGIC = 0x5A423832  # "ZB82" (explicit f_ent=46 in 16-byte header)


def unpack_afterstate_binary(raw_bytes: bytes) -> List[Dict[str, object]]:
    """Decode Rust `pack_afterstate_records_binary()` stream (v1, Gen 81 `.zbin v2`, and Gen 82 `.zbin v3`)."""
    mv = memoryview(raw_bytes)
    first_u32 = int(np.frombuffer(mv[0:4], dtype="<u4")[0])
    if first_u32 == ZBIN_V3_MAGIC and len(mv) >= 16:
        version = int(np.frombuffer(mv[4:8], dtype="<u4")[0])
        n_recs = int(np.frombuffer(mv[8:12], dtype="<u4")[0])
        rec_f_ent = int(np.frombuffer(mv[12:16], dtype="<u4")[0])
        if version >= 6 and len(mv) >= 20:
            rec_f_cand = int(np.frombuffer(mv[16:20], dtype="<u4")[0])
            pos = 20
        else:
            rec_f_cand = 32
            pos = 16
    elif first_u32 == ZBIN_V2_MAGIC and len(mv) >= 12:
        version = int(np.frombuffer(mv[4:8], dtype="<u4")[0])
        n_recs = int(np.frombuffer(mv[8:12], dtype="<u4")[0])
        rec_f_ent = F_ENT_LEGACY
        rec_f_cand = 32
        pos = 12
    else:
        version = 1
        n_recs = first_u32
        rec_f_ent = F_ENT_LEGACY
        rec_f_cand = 32
        pos = 4
    out: List[Dict[str, object]] = []
    for _ in range(n_recs):
        k = int(mv[pos])
        is_macro = int(mv[pos + 1])
        eco_id = int(mv[pos + 2])
        n_states = int(mv[pos + 3])
        pos += 4

        q_vals = np.frombuffer(mv[pos : pos + k * 4], dtype="<f4").copy()
        pos += k * 4
        pi_vals = np.frombuffer(mv[pos : pos + k * 4], dtype="<f4").copy()
        pos += k * 4
        aux_risk = np.frombuffer(mv[pos : pos + k * 2 * 2], dtype="<f2").reshape(k, 2).copy()
        pos += k * 4
        if version >= 2:
            se_vals = np.frombuffer(mv[pos : pos + k * 2], dtype="<f2").astype(np.float32)
            pos += k * 2
            sd_vals = np.frombuffer(mv[pos : pos + k * 2], dtype="<f2").astype(np.float32)
            pos += k * 2
        else:
            se_vals = np.zeros(k, dtype=np.float32)
            sd_vals = np.zeros(k, dtype=np.float32)
        if first_u32 == ZBIN_V3_MAGIC and version >= 4:
            v_root = float(np.frombuffer(mv[pos : pos + 4], dtype="<f4")[0])
            z_sym = float(np.frombuffer(mv[pos + 4 : pos + 8], dtype="<f4")[0])
            pos += 8
            has_z_sym = True
        else:
            v_root = float(np.dot(pi_vals, q_vals)) if k > 0 else 0.0
            z_sym = v_root
            has_z_sym = False
        if first_u32 == ZBIN_V3_MAGIC and version >= 5:
            q_sym_vals = np.frombuffer(mv[pos : pos + k * 4], dtype="<f4").copy()
            pos += k * 4
            pve_aux = np.frombuffer(mv[pos : pos + k * 5 * 2], dtype="<f2").reshape(k, 5).copy()
            pos += k * 5 * 2
            z_outcome = int(mv[pos])
            pos += 1
            z_ally_loss = float(np.frombuffer(mv[pos : pos + 2], dtype="<f2")[0])
            z_enemy_clr = float(np.frombuffer(mv[pos + 2 : pos + 4], dtype="<f2")[0])
            pos += 4
            has_v5_pve = True
        else:
            q_sym_vals = q_vals.copy()
            pve_aux = np.zeros((k, 5), dtype=np.float16)
            z_outcome = 0 if z_sym > 120.0 else (2 if z_sym < -120.0 else 1)
            z_ally_loss = 0.0
            z_enemy_clr = 1.0 if z_outcome == 0 else 0.0
            has_v5_pve = False
        cand_feats = np.frombuffer(mv[pos : pos + k * rec_f_cand * 2], dtype="<f2").reshape(k, rec_f_cand).copy()
        pos += k * rec_f_cand * 2

        states = []
        for _si in range(n_states):
            n_ent = int(mv[pos])
            pos += 1
            ent = np.frombuffer(mv[pos : pos + n_ent * rec_f_ent * 2], dtype="<f2").reshape(n_ent, rec_f_ent).copy()
            pos += n_ent * rec_f_ent * 2
            geom = np.frombuffer(mv[pos : pos + n_ent * 6], dtype="<i1").reshape(n_ent, 6).copy()
            pos += n_ent * 6
            los_u64 = np.frombuffer(mv[pos : pos + n_ent * 8], dtype="<u8").copy()
            pos += n_ent * 8
            glob = np.frombuffer(mv[pos : pos + F_GLOBAL * 2], dtype="<f2").copy()
            pos += F_GLOBAL * 2
            states.append((n_ent, ent, geom, los_u64, glob))

        extra_route: Dict[str, int] = {}
        if 2 <= is_macro <= 169:
            rt = is_macro - 2
            extra_route = {"doc_id": rt // 24, "reg_id": (rt % 24) // 6, "sym_id": rt % 6}
            is_macro = 0
        rec = {
            "k": k,
            "is_macro": is_macro,
            "eco_id": eco_id,
            "q": q_vals,
            "q_sym": q_sym_vals,
            "pi": pi_vals,
            "aux": aux_risk,
            "pve_aux": pve_aux,
            "se": se_vals,
            "sd": sd_vals,
            "v_root": v_root,
            "z_sym": z_sym,
            "z_outcome": z_outcome,
            "z_ally_loss": z_ally_loss,
            "z_enemy_clr": z_enemy_clr,
            "has_z_sym": has_z_sym,
            "has_v5_pve": has_v5_pve,
            "cand": cand_feats,
            "states": states,
        }
        if extra_route:
            rec.update(extra_route)
        out.append(rec)
    return out


class HexAfterstateNetGen79(nn.Module):
    """Gen 79 Phase 3 ~8.1M RTX 4090 Single-Track Deep True Afterstate Network (`d_model=320, n_heads=8, n_layers=6`).

    Unified Single-Track Backbone + Exact Antisymmetric Value + Auxiliary Risk + Delta Policy Scorer:
      1. Backbone (`gen79_afterstate_8m.onnx`): takes `(ent[B,N,40], pair[B,N,N,8], glob[B,16])`, runs
         6-layer Hex-Graph Transformer on `[s, swap(s)]` in ONE GPU batch -> outputs:
         - `h_board`: `[B, 320]` graph-level board representation
         - `v_anti`: `[B]` exact antisymmetric value `tanh(0.5 * (f_v(s) - f_v(swap(s))))` (`0.00e+00`)
         - `aux_risk`: `[B, 2]` sigmoid probabilities `[p_core_dead_next_r, p_morale_collapse_next_r]`
      2. Delta Policy Scorer (`gen79_afterstate_head.bin`, ~0.04ms CPU in Rust!):
         - Scores candidate `k` from `[h(s'_k) - h(s), h(s'_k), cand_feat_k, v_anti(s'_k), aux_risk(s'_k)]`
           plus residual `alpha_v * (v_anti(s'_k) - v_anti(s))`.
    """

    def __init__(
        self,
        d_model: int = 320,
        n_heads: int = 8,
        n_layers: int = 6,
        d_ff: int = 1280,
        head_hidden: int = 256,
        dropout: float = 0.08,
        f_ent: int = F_ENT,
        f_cand: int = F_CAND,
        f_global: int = F_GLOBAL,
        shared_pair_bias: bool = False,
        use_nat_win_aux: bool = False,
        nat_win_weight: float = 0.0,
        aux_dim: int = 2,
        use_dual_policy_head: bool = False,
        use_moe_val_head: bool = False,
    ):
        super().__init__()
        self.d_model = d_model
        self.n_heads = n_heads
        self.n_layers = n_layers
        self.d_ff = d_ff
        self.head_hidden = head_hidden
        self.f_ent = f_ent
        self.f_cand = f_cand
        self.f_global = f_global
        self.shared_pair_bias = bool(shared_pair_bias)
        self.use_nat_win_aux = bool(use_nat_win_aux)
        self.nat_win_weight = float(nat_win_weight)
        self.aux_dim = int(aux_dim)
        self.use_dual_policy_head = bool(use_dual_policy_head)
        self.use_moe_val_head = bool(use_moe_val_head)

        self.ent_in = nn.Sequential(
            nn.Linear(f_ent, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        if self.shared_pair_bias:
            # 16-channel Tensor-Core aligned hidden dim for optimal RTX 4090 TRT FP16 throughput!
            hid_p = max(16, n_heads * 2)
            self.shared_pair_bias_net = nn.Sequential(
                nn.Linear(F_PAIR, hid_p),
                nn.GELU(),
                nn.Linear(hid_p, n_heads),
            )
        else:
            self.shared_pair_bias_net = None
        self.blocks = nn.ModuleList(
            [
                HexGraphAttentionBlock(
                    d_model=d_model,
                    n_heads=n_heads,
                    d_ff=d_ff,
                    dropout=dropout,
                    use_external_bias=self.shared_pair_bias,
                )
                for _ in range(n_layers)
            ]
        )
        self.glob_in = nn.Sequential(
            nn.Linear(f_global, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        self.board_proj = nn.Sequential(
            nn.Linear(d_model * 7, d_model),
            nn.LayerNorm(d_model),
            nn.GELU(),
        )
        # Learned attention-pooling scorers (symmetric across Ally & Foe -> exact 0.00e+00 antisymmetry!)
        self.pool_attn_score = nn.Sequential(
            nn.Linear(d_model, d_model // 2),
            nn.GELU(),
            nn.Linear(d_model // 2, 1),
        )
        self.val_head = nn.Sequential(
            nn.Linear(d_model, d_model // 2),
            nn.LayerNorm(d_model // 2),
            nn.GELU(),
            nn.Linear(d_model // 2, 1),
        )
        if self.use_moe_val_head:
            # Gen 87 Scheme 2: secondary attrition value expert + strictly swap-invariant 8-dim phase gate
            self.val_head_attr = nn.Sequential(
                nn.Linear(d_model, d_model // 2),
                nn.LayerNorm(d_model // 2),
                nn.GELU(),
                nn.Linear(d_model // 2, 1),
            )
            self.val_moe_gate = nn.Sequential(
                nn.Linear(8, 16),
                nn.GELU(),
                nn.Linear(16, 1),
            )
        else:
            self.val_head_attr = None
            self.val_moe_gate = None
        self.aux_head = nn.Sequential(
            nn.Linear(d_model, d_model // 2),
            nn.LayerNorm(d_model // 2),
            nn.GELU(),
            nn.Linear(d_model // 2, self.aux_dim),
        )
        if self.use_nat_win_aux:
            self.nat_win_head = nn.Sequential(
                nn.Linear(d_model, d_model // 2),
                nn.LayerNorm(d_model // 2),
                nn.GELU(),
                nn.Linear(d_model // 2, 2),
            )
        else:
            self.nat_win_head = None

        # DeepSets Cross-Candidate Relative Delta Scorer (magic 0x47373949 "G79I", 1:1 with Rust CPU <0.12ms!)
        # Input per candidate k: [h_post - h_pre (D), h_post - h_post0 (D), h_post (D),
        #                         cand_k (32), cand_k - cand_0 (32),
        #                         v_pre, v_post, v_post - v_post0, aux_k[aux_dim], aux_k - aux_0 [aux_dim], is_base_arm]
        self.dim_in = d_model * 3 + f_cand * 2 + 4 + 2 * self.aux_dim
        self.u_dim = d_model
        self.delta_fc1 = nn.Linear(self.dim_in, self.u_dim)
        self.delta_ln1 = nn.LayerNorm(self.u_dim)
        self.delta_fc2 = nn.Linear(self.u_dim * 3, head_hidden)
        self.delta_ln2 = nn.LayerNorm(head_hidden)
        self.delta_drop = nn.Dropout(dropout)
        self.delta_fc3 = nn.Linear(head_hidden, 1)
        if self.use_dual_policy_head:
            # Gen 87 Scheme 1: secondary Pass-2 readout for pre-contact / opening phase (`G87H`, magic 0x47383748)
            self.delta_fc2_open = nn.Linear(self.u_dim * 3, head_hidden)
            self.delta_ln2_open = nn.LayerNorm(head_hidden)
            self.delta_fc3_open = nn.Linear(head_hidden, 1)
        else:
            self.delta_fc2_open = None
            self.delta_ln2_open = None
            self.delta_fc3_open = None

    def _pool_group_multiscale(self, h: torch.Tensor, mask_f: torch.Tensor, attn_logits: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Multi-scale Mean + Max + Learned-Attention pooling over one side's tokens (FP16-safe ONNX/TRT native!)."""
        cnt = mask_f.sum(dim=1, keepdim=True)  # [B, 1]
        has_any = (cnt > 0.5).to(h.dtype)
        m_u = mask_f.unsqueeze(-1)  # [B, N, 1]
        h_mean = (h * m_u).sum(dim=1) / cnt.clamp(min=1.0)
        # Elementwise Max using FP16-safe floor (-100.0; never overflows FP16 LayerNorm!)
        h_max_raw = (h * m_u + (1.0 - m_u) * (-100.0)).amax(dim=1)
        h_max = h_max_raw * has_any
        # Learned Attention Pool using FP16-safe mask (-500.0)
        a_sc = attn_logits.clamp(-30.0, 30.0) + (1.0 - mask_f) * (-500.0)
        a_w = F.softmax(a_sc, dim=1) * mask_f
        a_w = a_w / a_w.sum(dim=1, keepdim=True).clamp(min=1e-4)
        h_attn = (h * a_w.unsqueeze(-1)).sum(dim=1) * has_any
        return h_mean, h_max, h_attn

    def _encode_clean_board(self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor) -> torch.Tensor:
        if not torch.onnx.is_in_onnx_export() and ent.size(-1) > self.f_ent:
            ent = ent[..., : self.f_ent]
        raw_m = ((ent[..., 1] + ent[..., 2] + ent[..., 36] + ent[..., 37]) > 0.5).to(ent.dtype)
        slot0 = torch.ones_like(raw_m[:, :1])
        ent_mask_f = torch.cat([slot0, raw_m[:, 1:]], dim=1)

        h = self.ent_in(ent) * ent_mask_f.unsqueeze(-1)
        if self.shared_pair_bias_net is not None:
            inv_key = (1.0 - ent_mask_f).unsqueeze(1).unsqueeze(2)  # [B, 1, 1, N]
            shared_bias = self.shared_pair_bias_net(pair).permute(0, 3, 1, 2) + inv_key * (-500.0)
        else:
            shared_bias = None
        for blk in self.blocks:
            h = blk(h, pair, ent_mask_f, precomputed_bias=shared_bias)

        attn_l = self.pool_attn_score(h).squeeze(-1)  # [B, N]
        ally_m = (ent[..., 1] > 0.5).to(h.dtype)
        foe_m = (ent[..., 2] > 0.5).to(h.dtype)
        a_mean, a_max, a_attn = self._pool_group_multiscale(h, ally_m, attn_l)
        f_mean, f_max, f_attn = self._pool_group_multiscale(h, foe_m, attn_l)
        h_glob = self.glob_in(glob)
        return self.board_proj(torch.cat([a_mean, a_max, a_attn, f_mean, f_max, f_attn, h_glob], dim=-1))

    @staticmethod
    def _compute_phi_sym(ent_clean: torch.Tensor, glob_clean: torch.Tensor) -> torch.Tensor:
        """Strictly swap-invariant 8-dim phase summary phi_sym(s) == phi_sym(swap(s)) bit-for-bit."""
        any_actor = ((ent_clean[..., 1] + ent_clean[..., 2]) > 0.5).to(ent_clean.dtype)
        any_melee = any_actor * (ent_clean[..., 15] < 0.5).to(ent_clean.dtype)
        eng_melee = any_melee * (ent_clean[..., 29] > 0.01).to(ent_clean.dtype)
        eng_frac = eng_melee.sum(dim=1) / any_melee.sum(dim=1).clamp(min=1.0)
        return torch.stack(
            [
                glob_clean[..., 0],
                glob_clean[..., 10],
                glob_clean[..., 12],
                eng_frac,
                glob_clean[..., 2] + glob_clean[..., 3],
                glob_clean[..., 4] + glob_clean[..., 5],
                glob_clean[..., 6] + glob_clean[..., 7],
                glob_clean[..., 8] + glob_clean[..., 9],
            ],
            dim=-1,
        )

    def _eval_val_raw(
        self,
        h: torch.Tensor,
        ent_clean: Optional[torch.Tensor] = None,
        glob_clean: Optional[torch.Tensor] = None,
    ) -> torch.Tensor:
        v_r = self.val_head(h).squeeze(-1)
        if self.val_head_attr is not None and self.val_moe_gate is not None and ent_clean is not None and glob_clean is not None:
            phi_sym = self._compute_phi_sym(ent_clean, glob_clean)
            alpha = torch.sigmoid(self.val_moe_gate(phi_sym)).squeeze(-1)
            v_attr = self.val_head_attr(h).squeeze(-1)
            v_r = (1.0 - alpha) * v_r + alpha * v_attr
        if self.nat_win_head is not None and self.nat_win_weight != 0.0:
            nw = torch.sigmoid(self.nat_win_head(h))
            v_r = v_r + self.nat_win_weight * (nw[:, 0] - nw[:, 1])
        return v_r

    def _activate_aux_1b(self, aux_raw: torch.Tensor) -> torch.Tensor:
        if self.aux_dim >= 6:
            p_3way = F.softmax(aux_raw[:, :3], dim=-1)
            p_cont = torch.sigmoid(aux_raw[:, 3:])
            return torch.cat([p_3way, p_cont], dim=-1)
        return torch.sigmoid(aux_raw)

    def _activate_aux_2b(self, aux_pos: torch.Tensor, aux_neg: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        if self.aux_dim >= 6:
            # Exact perspective-symmetric 3-way outcome probabilities:
            # P_win(swap(s)) == P_loss(s) and P_timeout(swap(s)) == P_timeout(s) identically!
            sym_w = 0.5 * (aux_pos[:, 0] + aux_neg[:, 2])
            sym_t = 0.5 * (aux_pos[:, 1] + aux_neg[:, 1])
            sym_l = 0.5 * (aux_pos[:, 2] + aux_neg[:, 0])
            sym_logits = torch.stack([sym_w, sym_t, sym_l], dim=-1)
            p_3way = F.softmax(sym_logits, dim=-1)
            p_cont = torch.sigmoid(aux_pos[:, 3:])
            return torch.cat([p_3way, p_cont], dim=-1), torch.cat([sym_logits, aux_pos[:, 3:]], dim=-1)
        return torch.sigmoid(aux_pos), aux_pos

    def forward_board_1b(
        self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Single-pass 1B backbone for fast True Afterstate Policy inference (2x fewer FLOPs vs 2B swap!).
        Returns `(h_pos [B, D], v_raw [B], aux_prob [B, aux_dim])`.
        """
        ent_c = ent.clamp(-3.0, 3.0)
        glob_c = glob.clamp(-3.0, 3.0)
        ent_clean = torch.cat([torch.zeros_like(ent_c[..., :1]), ent_c[..., 1:]], dim=-1)
        glob_clean = torch.cat([glob_c[..., :13], torch.zeros_like(glob_c[..., 13:14]), glob_c[..., 14:]], dim=-1)

        h_pos = self._encode_clean_board(ent_clean, pair, glob_clean)
        v_raw = self._eval_val_raw(h_pos, ent_clean, glob_clean)
        aux_prob = self._activate_aux_1b(self.aux_head(h_pos))
        return h_pos, v_raw, aux_prob

    def forward_board(
        self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Single-track 2B backbone pass returning `(h_board [B, D], v_anti [B], aux_prob [B, aux_dim])`.
        Guarantees exact `|V(s) + V(swap(s))| == 0.00e+00` and (when aux_dim>=6) exact `|P_win(swap)-P_loss| == 0.00e+00`!
        """
        ent_c = ent.clamp(-3.0, 3.0)
        glob_c = glob.clamp(-3.0, 3.0)
        ent_clean = torch.cat([torch.zeros_like(ent_c[..., :1]), ent_c[..., 1:]], dim=-1)
        glob_clean = torch.cat([glob_c[..., :13], torch.zeros_like(glob_c[..., 13:14]), glob_c[..., 14:]], dim=-1)

        ent_s, pair_s, glob_s = swap_perspective_tensors(ent_clean, pair, glob_clean)
        ent_both = torch.cat([ent_clean, ent_s], dim=0)
        pair_both = torch.cat([pair, pair_s], dim=0)
        glob_both = torch.cat([glob_clean, glob_s], dim=0)

        h_both = self._encode_clean_board(ent_both, pair_both, glob_both)
        v_both = self._eval_val_raw(h_both, ent_both, glob_both)
        aux_both = self.aux_head(h_both)
        h_pos, _h_neg = h_both.chunk(2, dim=0)
        v_pos, v_neg = v_both.chunk(2, dim=0)
        aux_pos, aux_neg = aux_both.chunk(2, dim=0)
        v_anti = torch.tanh(0.5 * (v_pos - v_neg))
        aux_prob, _ = self._activate_aux_2b(aux_pos, aux_neg)
        return h_pos, v_anti, aux_prob

    def forward_board_train(
        self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        """Training/calibration pass returning `(h_pos, v_anti, v_pos_raw, v_neg_raw, aux_prob, aux_logits)`.
        Enables exact antisymmetric value supervision + zero-centering symmetry anchor `(v_pos + v_neg)^2`
        + 1:1 `1B` `tanh(v_pos_raw)` parity for the G79I policy head!
        """
        ent_c = ent.clamp(-3.0, 3.0)
        glob_c = glob.clamp(-3.0, 3.0)
        ent_clean = torch.cat([torch.zeros_like(ent_c[..., :1]), ent_c[..., 1:]], dim=-1)
        glob_clean = torch.cat([glob_c[..., :13], torch.zeros_like(glob_c[..., 13:14]), glob_c[..., 14:]], dim=-1)

        ent_s, pair_s, glob_s = swap_perspective_tensors(ent_clean, pair, glob_clean)
        ent_both = torch.cat([ent_clean, ent_s], dim=0)
        pair_both = torch.cat([pair, pair_s], dim=0)
        glob_both = torch.cat([glob_clean, glob_s], dim=0)
        h_both = self._encode_clean_board(ent_both, pair_both, glob_both)
        v_both = self._eval_val_raw(h_both, ent_both, glob_both)
        aux_both = self.aux_head(h_both)
        h_pos, _ = h_both.chunk(2, dim=0)
        v_pos, v_neg = v_both.chunk(2, dim=0)
        aux_pos, aux_neg = aux_both.chunk(2, dim=0)
        v_anti = torch.tanh(0.5 * (v_pos - v_neg))
        aux_prob, aux_logits = self._activate_aux_2b(aux_pos, aux_neg)
        return h_pos, v_anti, v_pos, v_neg, aux_prob, aux_logits

    def forward_board_train_g84(
        self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        """Gen 84 dual-head training pass exposing raw `aux_pos` & `aux_neg` for 1B-vs-2B 3-way symmetry anchoring."""
        ent_c = ent.clamp(-3.0, 3.0)
        glob_c = glob.clamp(-3.0, 3.0)
        ent_clean = torch.cat([torch.zeros_like(ent_c[..., :1]), ent_c[..., 1:]], dim=-1)
        glob_clean = torch.cat([glob_c[..., :13], torch.zeros_like(glob_c[..., 13:14]), glob_c[..., 14:]], dim=-1)

        ent_s, pair_s, glob_s = swap_perspective_tensors(ent_clean, pair, glob_clean)
        ent_both = torch.cat([ent_clean, ent_s], dim=0)
        pair_both = torch.cat([pair, pair_s], dim=0)
        glob_both = torch.cat([glob_clean, glob_s], dim=0)
        h_both = self._encode_clean_board(ent_both, pair_both, glob_both)
        v_both = self._eval_val_raw(h_both, ent_both, glob_both)
        aux_both = self.aux_head(h_both)
        h_pos, _ = h_both.chunk(2, dim=0)
        v_pos, v_neg = v_both.chunk(2, dim=0)
        aux_pos, aux_neg = aux_both.chunk(2, dim=0)
        v_anti = torch.tanh(0.5 * (v_pos - v_neg))
        aux_prob_sym, aux_logits_sym = self._activate_aux_2b(aux_pos, aux_neg)
        return h_pos, v_anti, v_pos, v_neg, aux_prob_sym, aux_logits_sym, aux_pos, aux_neg

    def forward_board_with_aux_logits(
        self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        h_pos, v_anti, _, _, aux_prob, aux_logits = self.forward_board_train(ent, pair, glob)
        return h_pos, v_anti, aux_prob, aux_logits

    def score_candidates_set(
        self,
        h_pre_pad: torch.Tensor,     # [B_nd, 1, D]
        h_post_pad: torch.Tensor,    # [B_nd, K_max, D]
        cand_pad: torch.Tensor,      # [B_nd, K_max, F_CAND]
        v_pre_pad: torch.Tensor,     # [B_nd, 1]
        v_post_pad: torch.Tensor,    # [B_nd, K_max]
        aux_post_pad: torch.Tensor,  # [B_nd, K_max, aux_dim]
        k_mask: torch.Tensor,        # [B_nd, K_max] bool
        g_open: Optional[torch.Tensor] = None,  # [B_nd] optional continuous pre-contact weight in [0, 1]
    ) -> torch.Tensor:
        """DeepSets Cross-Candidate Relative True Afterstate Scorer (1:1 exact match with Rust G79I / G87H head!).
        Explicitly contrasts each candidate `k` against pre-state `s`, Plan A baseline `s'_0`,
        and the mean/max of ALL competing candidates `0..K-1`!
        """
        if not torch.onnx.is_in_onnx_export() and cand_pad.size(-1) > self.f_cand:
            cand_pad = cand_pad[..., : self.f_cand]
        B_nd, K_max, _ = h_post_pad.shape
        h_p0 = h_post_pad[:, 0:1, :]
        c_0 = cand_pad[:, 0:1, :]
        v_p0 = v_post_pad[:, 0:1]
        aux_0 = aux_post_pad[:, 0:1, :]

        # Detach v_post so mid-turn AP drop never poisons policy gradients!
        vp_d = v_post_pad.detach()
        v0_d = v_p0.detach()
        vpre_d = v_pre_pad.detach().expand(B_nd, K_max)
        ax_d = aux_post_pad.detach()
        ax0_d = aux_0.detach()

        is_base = torch.zeros(B_nd, K_max, 1, dtype=h_post_pad.dtype, device=h_post_pad.device)
        is_base[:, 0, 0] = 1.0
        c_cl = cand_pad.clamp(-3.0, 3.0)
        c0_cl = c_0.clamp(-3.0, 3.0)

        scalars = torch.cat(
            [
                vpre_d.unsqueeze(-1),
                vp_d.unsqueeze(-1),
                (vp_d - v0_d).unsqueeze(-1),
                ax_d,
                ax_d - ax0_d,
                is_base,
            ],
            dim=-1,
        )
        x = torch.cat(
            [
                h_post_pad - h_pre_pad,
                h_post_pad - h_p0,
                h_post_pad,
                c_cl,
                c_cl - c0_cl,
                scalars,
            ],
            dim=-1,
        )
        u = F.gelu(self.delta_ln1(self.delta_fc1(x)), approximate="tanh")
        km_f = k_mask.to(u.dtype).unsqueeze(-1)
        u_mean = (u * km_f).sum(dim=1, keepdim=True) / km_f.sum(dim=1, keepdim=True).clamp(min=1.0)
        u_max = (u * km_f + (1.0 - km_f) * (-1e4)).amax(dim=1, keepdim=True)
        z = torch.cat([u, u - u_mean, u - u_max], dim=-1)
        h2 = F.gelu(self.delta_ln2(self.delta_fc2(z)), approximate="tanh")
        h2 = self.delta_drop(h2)
        logits_combat = self.delta_fc3(h2).squeeze(-1)
        if self.use_dual_policy_head and self.delta_fc2_open is not None and g_open is not None:
            h2_open = F.gelu(self.delta_ln2_open(self.delta_fc2_open(z)), approximate="tanh")
            h2_open = self.delta_drop(h2_open)
            logits_open = self.delta_fc3_open(h2_open).squeeze(-1)
            go = g_open.to(logits_combat.dtype).clamp(0.0, 1.0).unsqueeze(-1)
            return (1.0 - go) * logits_combat + go * logits_open
        return logits_combat

    def export_head_binary(self, out_path: pathlib.Path, head_magic: str = "auto") -> pathlib.Path:
        """Export DeepSets Cross-Candidate Scorer Head (`G79I`, `G87H`, or `G88H`) for Rust CPU (<0.15ms)."""
        import struct

        out_path = pathlib.Path(out_path)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        is_dual = bool(self.use_dual_policy_head and self.delta_fc2_open is not None)
        if is_dual and head_magic == "G88H":
            magic = 0x47383848
        elif is_dual:
            magic = 0x47383748
        else:
            magic = 0x47373949
        header = struct.pack("<IIIII", magic, self.d_model, self.dim_in, self.u_dim, self.head_hidden)
        arrays = [
            self.delta_fc1.weight,
            self.delta_fc1.bias,
            self.delta_ln1.weight,
            self.delta_ln1.bias,
            self.delta_fc2.weight,
            self.delta_fc2.bias,
            self.delta_ln2.weight,
            self.delta_ln2.bias,
            self.delta_fc3.weight,
            self.delta_fc3.bias,
        ]
        if is_dual:
            arrays.extend(
                [
                    self.delta_fc2_open.weight,
                    self.delta_fc2_open.bias,
                    self.delta_ln2_open.weight,
                    self.delta_ln2_open.bias,
                    self.delta_fc3_open.weight,
                    self.delta_fc3_open.bias,
                ]
            )
        with open(out_path, "wb") as f:
            f.write(header)
            for arr in arrays:
                f.write(arr.detach().float().cpu().contiguous().numpy().astype("<f4").tobytes())
        return out_path


class _AfterstateBackboneExport(nn.Module):
    """Single-pass 1B ONNX export wrapper (eliminates wasted 2x [s, swap(s)] on K policy afterstates!)."""

    def __init__(self, net: HexAfterstateNetGen79):
        super().__init__()
        self.net = net

    def forward(self, ent: torch.Tensor, pair: torch.Tensor, glob: torch.Tensor):
        return self.net.forward_board_1b(ent, pair, glob)


def export_afterstate_gen79_to_onnx(
    model: HexAfterstateNetGen79,
    onnx_path: pathlib.Path,
    head_path: pathlib.Path,
    head_magic: str = "auto",
) -> Tuple[pathlib.Path, pathlib.Path]:
    """Export Gen 79 ~8.87M Single-Track 1B True Afterstate Backbone to dynamic-(B, N) ONNX + binary G79I Head."""
    model_cpu = model.eval().cpu()
    onnx_path = pathlib.Path(onnx_path)
    onnx_path.parent.mkdir(parents=True, exist_ok=True)

    wrapper = _AfterstateBackboneExport(model_cpu).eval()
    d_ent = torch.zeros(2, 32, int(model_cpu.f_ent), dtype=torch.float32)
    d_ent[:, 0, 1] = 1.0
    d_ent[:, 1, 2] = 1.0
    d_pair = torch.zeros(2, 32, 32, F_PAIR, dtype=torch.float32)
    d_glob = torch.zeros(2, F_GLOBAL, dtype=torch.float32)

    torch.onnx.export(
        wrapper,
        (d_ent, d_pair, d_glob),
        str(onnx_path),
        input_names=["ent", "pair", "glob"],
        output_names=["h_board", "v_raw", "aux_risk"],
        dynamic_axes={
            "ent": {0: "B", 1: "N"},
            "pair": {0: "B", 1: "N", 2: "N"},
            "glob": {0: "B"},
            "h_board": {0: "B"},
            "v_raw": {0: "B"},
            "aux_risk": {0: "B"},
        },
        opset_version=17,
        do_constant_folding=True,
        dynamo=False,
    )
    model_cpu.export_head_binary(head_path, head_magic=head_magic)
    return onnx_path, head_path


def compute_g_open_torch(ent_pre: torch.Tensor, glob_pre: torch.Tensor) -> torch.Tensor:
    """Bit-for-bit PyTorch mirror of Rust `search.rs::compute_g_open_from_compact`.
    Uses ally melee (`ent[...,1]>0.5 & ent[...,15]<0.5`), engaged (`ent[...,29]>0.01`),
    and `d_min = glob[...,10] * 15.0` -> `sigmoid(0.85 * (d_min - 2.2) - 5.0 * r_eng)`.
    """
    ally_melee = ((ent_pre[..., 1] > 0.5) & (ent_pre[..., 15] < 0.5)).to(torch.float32)
    eng_melee = ally_melee * (ent_pre[..., 29] > 0.01).to(torch.float32)
    r_eng = eng_melee.sum(dim=1) / ally_melee.sum(dim=1).clamp(min=1.0)
    d_min = glob_pre[..., 10].to(torch.float32) * 15.0
    z = 0.85 * (d_min - 2.2) - 5.0 * r_eng
    return torch.sigmoid(z)


def build_gen88_afterstate(
    dropout: float = 0.06,
    n_layers: int = 6,
    use_dual_policy_head: bool = True,
    use_moe_val_head: bool = False,
    f_ent: int = F_ENT,
    f_cand: int = F_CAND,
) -> HexAfterstateNetGen79:
    """Build Gen 88/90 antisymmetric afterstate network (6L ~9.13M/10.1M primary; dynamic F_ENT/F_CAND)."""
    return HexAfterstateNetGen79(
        d_model=320,
        n_heads=8,
        n_layers=int(n_layers),
        d_ff=1280,
        head_hidden=256,
        dropout=dropout,
        f_ent=int(f_ent),
        f_cand=int(f_cand),
        f_global=F_GLOBAL,
        shared_pair_bias=True,
        use_nat_win_aux=False,
        nat_win_weight=0.0,
        aux_dim=6,
        use_dual_policy_head=use_dual_policy_head,
        use_moe_val_head=use_moe_val_head,
    )


def zero_init_residual_extra_layers(model: HexAfterstateNetGen79, base_layers: int = 6) -> None:
    """Zero-init output projections of extra residual Transformer layers (`blocks[base_layers:]`) for identity warm-start."""
    with torch.no_grad():
        for li in range(int(base_layers), len(model.blocks)):
            blk = model.blocks[li]
            nn.init.zeros_(blk.out_proj.weight)
            nn.init.zeros_(blk.out_proj.bias)
            nn.init.zeros_(blk.ffn[3].weight)
            nn.init.zeros_(blk.ffn[3].bias)


def build_gen87_afterstate_10m(
    dropout: float = 0.08,
    use_dual_policy_head: bool = False,
    use_moe_val_head: bool = False,
) -> HexAfterstateNetGen79:
    """Build Gen 87 ~9.4-9.7M antisymmetric afterstate network with optional Scheme 1 (G87H Dual-Head) & Scheme 2 (MoE Value)."""
    return HexAfterstateNetGen79(
        d_model=320,
        n_heads=8,
        n_layers=6,
        d_ff=1280,
        head_hidden=256,
        dropout=dropout,
        f_ent=54,
        f_cand=F_CAND,
        f_global=F_GLOBAL,
        shared_pair_bias=True,
        use_nat_win_aux=False,
        nat_win_weight=0.0,
        aux_dim=6,
        use_dual_policy_head=use_dual_policy_head,
        use_moe_val_head=use_moe_val_head,
    )


def init_gen87_optional_heads_from_base(model: HexAfterstateNetGen79) -> None:
    """Zero-jump warm-start: clone combat policy readout -> open readout and single val_head -> val_head_attr."""
    with torch.no_grad():
        if model.use_dual_policy_head and model.delta_fc2_open is not None:
            model.delta_fc2_open.load_state_dict(model.delta_fc2.state_dict())
            model.delta_ln2_open.load_state_dict(model.delta_ln2.state_dict())
            model.delta_fc3_open.load_state_dict(model.delta_fc3.state_dict())
        if model.use_moe_val_head and model.val_head_attr is not None and model.val_moe_gate is not None:
            model.val_head_attr.load_state_dict(model.val_head.state_dict())
            for p in model.val_moe_gate.parameters():
                p.mul_(0.1)


def build_gen84_afterstate_10m(dropout: float = 0.08) -> HexAfterstateNetGen79:
    """Build Gen 84 ~9.4M dual-head antisymmetric afterstate network (F_ENT=54, aux_dim=6, shared_pair_bias=True)."""
    return HexAfterstateNetGen79(
        d_model=320,
        n_heads=8,
        n_layers=6,
        d_ff=1280,
        head_hidden=256,
        dropout=dropout,
        f_ent=54,
        f_cand=F_CAND,
        f_global=F_GLOBAL,
        shared_pair_bias=True,
        use_nat_win_aux=False,
        nat_win_weight=0.0,
        aux_dim=6,
    )


class Gen79AfterstateInference:
    """Drop-in Gen 79 Phase 3 RTX 4090 Single-Track 1B True Afterstate ONNX/TRT Wrapper (`gen79_afterstate_8m.onnx`)."""

    def __init__(
        self,
        onnx_path: pathlib.Path,
        head_path: pathlib.Path,
        temperature: float = 1.15,
        prefer_trt: bool = True,
    ):
        assert rs is not None and hasattr(rs, "ort_load_models_ext")
        self.onnx_path = pathlib.Path(onnx_path)
        self.head_path = pathlib.Path(head_path)
        self.temperature = float(temperature)
        self.version = 4
        self.supports_atomic_v2 = True
        self.supports_v3 = True
        self.supports_afterstate_v4 = True
        self.use_rust_ort = True

        dll_path = None
        try:
            import onnxruntime as _py_ort

            cand_dll = pathlib.Path(_py_ort.__file__).resolve().parent / "capi" / "onnxruntime.dll"
            if cand_dll.exists():
                dll_path = str(cand_dll)
        except Exception:
            pass
        # `ort_load_models_ext` now warms ALL 8 fixed buckets (N in {32, 64} x B in {1, 16, 64, 128}) automatically!
        m_msg = rs.ort_load_models_ext(None, None, str(self.onnx_path), dll_path, True, bool(prefer_trt))
        h_msg = rs.ort_load_afterstate_head(str(self.head_path))
        self.ort_info = f"{m_msg} | {h_msg}"

    def predict_from_json(
        self,
        snap_json: str,
        root_uid: int = 0,
        mode_macro: bool = False,
        compute_value: bool = False,
        fallback_regime: int = 0,
    ) -> Dict[str, object]:
        raw = rs.ort_predict_afterstate_json(
            snap_json, int(root_uid), int(fallback_regime), bool(mode_macro), float(self.temperature)
        )
        return json.loads(raw)


HexAfterstateNetGen82 = HexAfterstateNetGen79


def build_gen82_afterstate_9m(
    dropout: float = 0.08,
    f_ent: int = 46,
    shared_pair_bias: bool = True,
    use_nat_win_aux: bool = False,
    nat_win_weight: float = 0.0,
) -> HexAfterstateNetGen79:
    """Construct Gen 82/83 ~9M True Afterstate Network (`d_model=320, n_heads=8, n_layers=6, d_ff=1280, f_ent=46`)."""
    return HexAfterstateNetGen79(
        d_model=320,
        n_heads=8,
        n_layers=6,
        d_ff=1280,
        head_hidden=256,
        dropout=dropout,
        f_ent=f_ent,
        f_cand=F_CAND,
        f_global=F_GLOBAL,
        shared_pair_bias=shared_pair_bias,
        use_nat_win_aux=use_nat_win_aux,
        nat_win_weight=nat_win_weight,
    )


