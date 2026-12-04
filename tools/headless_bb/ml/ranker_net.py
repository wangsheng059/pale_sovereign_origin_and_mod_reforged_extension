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

try:
    import headless_bb_rs as rs
except ImportError:
    rs = None


MAX_NN_ENTITIES = 64
F_ENT = 40
F_PAIR = 8
MAX_NN_CANDS = 6
F_CAND = 32
F_GLOBAL = 16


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

    def __init__(self, d_model: int = 192, n_heads: int = 6, d_ff: int = 384, dropout: float = 0.08):
        super().__init__()
        assert d_model % n_heads == 0
        self.d_model = d_model
        self.n_heads = n_heads
        self.d_head = d_model // n_heads
        self.scale = 1.0 / math.sqrt(self.d_head)
        self.dropout_p = float(dropout)

        self.norm1 = nn.LayerNorm(d_model)
        self.qkv = nn.Linear(d_model, d_model * 3)
        self.out_proj = nn.Linear(d_model, d_model)
        self.pair_bias = nn.Sequential(
            nn.Linear(F_PAIR, n_heads * 2),
            nn.GELU(),
            nn.Linear(n_heads * 2, n_heads),
        )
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

    def forward(self, x: torch.Tensor, pair: torch.Tensor, ent_mask_f: torch.Tensor) -> torch.Tensor:
        B, N, D = x.shape
        h = self.norm1(x)
        qkv = self.qkv(h).view(B, N, 3, self.n_heads, self.d_head)
        q = qkv[:, :, 0].transpose(1, 2)  # [B, H, N, dh]
        k = qkv[:, :, 1].transpose(1, 2)
        v = qkv[:, :, 2].transpose(1, 2)

        bias = self.pair_bias(pair).permute(0, 3, 1, 2)  # [B, H, N, N]
        inv_key = (1.0 - ent_mask_f).unsqueeze(1).unsqueeze(2)  # [B, 1, 1, N]
        scores = torch.matmul(q, k.transpose(-2, -1)) * self.scale + bias + inv_key * (-1e4)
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
                # Optimal heterogeneous EP split:
                # - Lite Policy (<=20MB, B=1 dynamic-N) runs fastest on CPU EP (~2.1 ms < 2.5 ms, zero PCIe jitter!)
                # - Deep Policy (>20MB, 10M+ params) & Wave-Batched Value (B=24..36) run on CUDA EP (auto-fallback CPU!)
                pol_use_cuda = (self.policy_onnx.stat().st_size > 20 * 1024 * 1024)
                pol_msg = rs.ort_load_models(str(self.policy_onnx), None, dll_path, pol_use_cuda)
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
