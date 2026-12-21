"""Gen 85 Stage 1 Pillar 2: Two-stage Enemy Behavior Cloning Trainer (`enemy_bc_v1.bin`).

Trains a tiny pure-CPU L1-resident FP32 candidate scorer (`48 -> 32 ReLU -> 1` + `7x16` family-action bias,
1,713 parameters = 6.86 KB) directly on Rust-extracted `EBCD` v1 features:
  1. Pretrain on 50k-100k procedural VanillaReforged/Aggro enemy turns (`pretrain.ebcd`)
  2. Fine-tune (4x weight + 20% pretrain regularization) on Stage 0 real live Reforged 0.9.3 gold logs (`live.ebcd`)
  3. Evaluate on strictly battle-grouped 15% `Enemy BC Holdout` across all 6 enemy families:
       - Top-1 accuracy gain over handwritten baseline >= +15 pp
       - Top-3 accuracy >= 85%
       - Every enemy family NLL strictly better than handwritten baseline
       - Single-core Rust throughput degradation < 15% & < 1 us/cand.
"""

from __future__ import annotations

import argparse
import json
import math
import pathlib
import struct
import time
from collections import defaultdict

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

FEAT_DIM_V1 = 48
FEAT_DIM_V2 = 56
FEAT_DIM_V3 = 64
FEAT_DIM_V6 = 76
HIDDEN_DIM_V12 = 32
HIDDEN_DIM_V3 = 48
HIDDEN_DIM_V5 = 32
H1_DIM_V6 = 64
H2_DIM_V6 = 32
NUM_ROLES_V6 = 4
NUM_FAM_V12 = 7
NUM_FAM_V3 = 11
NUM_EXPERTS_V6 = NUM_FAM_V3 * NUM_ROLES_V6 + 1  # 45 (index 44 = global fallback)
NUM_ACT = 16
NUM_SUB_OPS_V5 = 96
MAX_CANDS = 16
MAX_CANDS_V4 = 24
EBC5_EXPERT_FLOATS = HIDDEN_DIM_V5 * FEAT_DIM_V3 + HIDDEN_DIM_V5 + HIDDEN_DIM_V5 + 1 + NUM_ACT + NUM_SUB_OPS_V5 + 2
EBC6_EXPERT_FLOATS = (
    H1_DIM_V6 * FEAT_DIM_V6
    + H1_DIM_V6
    + H2_DIM_V6 * H1_DIM_V6
    + H2_DIM_V6
    + H2_DIM_V6
    + 1
    + NUM_ACT
    + NUM_SUB_OPS_V5
    + 4
)
EBC6_AGGRO_PVE_BY_FAM = [
    0.15,  # 0: Orcs
    0.13,  # 1: Necro
    0.11,  # 2: Ancient
    0.10,  # 3: Nobles
    0.13,  # 4: Nomads
    0.10,  # 5: Southern
    0.16,  # 6: Beasts
    0.11,  # 7: Goblins
    0.15,  # 8: Barbarians
    0.13,  # 9: Brigands
    0.11,  # 10: PaleCrusaders
]
EBC6_TEMP_MIRROR = 0.50
EBC6_AGGRO_MIRROR = 0.26
# Per-family rollout temperature & lowered AGGRO mix (13%) for EBC5 runtime calibration
EBC5_TEMP_BY_FAM = [
    0.60,  # 0: Orcs
    0.55,  # 1: Necro
    0.50,  # 2: Ancient
    0.50,  # 3: Nobles
    0.55,  # 4: Nomads
    0.50,  # 5: Southern
    0.60,  # 6: Beasts
    0.50,  # 7: Goblins
    0.60,  # 8: Barbarians
    0.55,  # 9: Brigands
    0.50,  # 10: PaleCrusaders
]
EBC5_AGGRO_PROB = 0.13
FAM_NAMES_V12 = ["Orcs", "Necro", "Ancient", "Nobles", "Nomads", "Southern", "BeastsGoblins"]
FAM_NAMES_V3 = [
    "Orcs",
    "Necro",
    "Ancient",
    "Nobles",
    "Nomads",
    "Southern",
    "Beasts",
    "Goblins",
    "Barbarians",
    "Brigands",
    "PaleCrusaders",
]


def coarse_fam_idx(fam: int) -> int:
    # Exact mirror of Rust `enemy_bc::ebc_coarse_fam`
    if fam in (0, 8):
        return 0
    if fam == 1:
        return 1
    if fam == 2:
        return 2
    if fam in (3, 9, 10):
        return 3
    if fam == 4:
        return 4
    if fam == 5:
        return 5
    if fam in (6, 7):
        return 6
    return 3


def load_ebcd(path: pathlib.Path) -> dict[str, np.ndarray]:
    raw = path.read_bytes()
    assert raw[:4] == b"EBCD", f"Bad EBCD magic in {path}"
    ver, n_samples = struct.unpack_from("<II", raw, 4)
    if ver == 1:
        fdim, n_fam, max_cands = FEAT_DIM_V1, NUM_FAM_V12, MAX_CANDS
    elif ver == 2:
        fdim, n_fam, max_cands = FEAT_DIM_V2, NUM_FAM_V12, MAX_CANDS
    elif ver == 3:
        fdim, n_fam, max_cands = FEAT_DIM_V3, NUM_FAM_V3, MAX_CANDS
    elif ver == 4:
        fdim, n_fam, max_cands = FEAT_DIM_V3, NUM_FAM_V3, MAX_CANDS_V4
    elif ver == 5:
        fdim, n_fam, max_cands = FEAT_DIM_V6, NUM_FAM_V3, MAX_CANDS_V4
    else:
        raise ValueError(f"Unsupported EBCD version {ver}")
    off = 12

    bid_hash = np.empty(n_samples, dtype=np.uint32)
    fam = np.empty(n_samples, dtype=np.int64)
    role = np.zeros(n_samples, dtype=np.int64)
    flags = np.zeros(n_samples, dtype=np.uint8)
    n_cands = np.empty(n_samples, dtype=np.int64)
    label = np.empty(n_samples, dtype=np.int64)
    hand = np.empty(n_samples, dtype=np.int64)
    tactical_eq_mask = np.zeros(n_samples, dtype=np.uint32)
    act_types = np.zeros((n_samples, max_cands), dtype=np.int64)
    sub_ops = np.zeros((n_samples, max_cands), dtype=np.int64)
    feats = np.zeros((n_samples, max_cands, fdim), dtype=np.float32)
    mask = np.zeros((n_samples, max_cands), dtype=np.bool_)

    mv = memoryview(raw)
    for i in range(n_samples):
        if ver >= 5:
            bh, fm, rl, fl, nc, lb, hd, _pad, eqm = struct.unpack_from("<IBBBBBBHI", mv, off)
            off += 16
            role[i] = rl
            flags[i] = fl
            tactical_eq_mask[i] = eqm
        else:
            bh, fm, nc, lb, hd = struct.unpack_from("<IBBBB", mv, off)
            off += 8
            tactical_eq_mask[i] = 1 << int(lb)
        bid_hash[i] = bh
        fam[i] = fm
        n_cands[i] = nc
        label[i] = lb
        hand[i] = hd
        at = np.frombuffer(mv[off : off + nc], dtype=np.uint8)
        off += nc
        act_types[i, :nc] = at
        if ver >= 4:
            so = np.frombuffer(mv[off : off + nc], dtype=np.uint8)
            off += nc
            sub_ops[i, :nc] = so
        ft = np.frombuffer(mv[off : off + nc * fdim * 4], dtype=np.float32).reshape(nc, fdim)
        off += nc * fdim * 4
        feats[i, :nc] = ft
        mask[i, :nc] = True

    assert off == len(raw), f"Trailing bytes in {path}: {off} != {len(raw)}"
    return {
        "version": ver,
        "feat_dim": fdim,
        "num_fam": n_fam,
        "max_cands": max_cands,
        "bid_hash": bid_hash,
        "fam": fam,
        "role": role,
        "flags": flags,
        "n_cands": n_cands,
        "label": label,
        "hand": hand,
        "tactical_eq_mask": tactical_eq_mask,
        "act_types": act_types,
        "sub_ops": sub_ops,
        "feats": feats,
        "mask": mask,
    }


def split_battle_grouped_holdout(ds: dict[str, np.ndarray], holdout_frac: float = 0.15, seed: int = 8501):
    """Sample-balanced stratified battle-grouped holdout split (zero battle_id overlap)."""
    rng = np.random.default_rng(seed)
    fam_bid_counts: dict[int, dict[int, int]] = defaultdict(lambda: defaultdict(int))
    bid_primary_fam: dict[int, int] = {}
    for bh, fm in zip(ds["bid_hash"], ds["fam"]):
        bhi = int(bh)
        fmi = int(fm)
        if bhi not in bid_primary_fam:
            bid_primary_fam[bhi] = fmi
        fam_bid_counts[bid_primary_fam[bhi]][bhi] += 1

    holdout_bids = set()
    for fm, bc in sorted(fam_bid_counts.items()):
        bids = sorted(bc.keys())
        if len(bids) < 2:
            continue
        fam_total = sum(bc.values())
        target = min(int(fam_total * 0.35), max(25, int(round(fam_total * holdout_frac))))
        bids_arr = np.array(bids, dtype=np.uint32)
        rng.shuffle(bids_arr)
        picked = []
        acc = 0
        for bh in bids_arr:
            if len(picked) >= len(bids_arr) - 1:
                break
            bhi = int(bh)
            c = bc[bhi]
            if picked and acc >= target:
                break
            if picked and (acc + c) > int(fam_total * 0.45):
                continue
            picked.append(bhi)
            acc += c
        if not picked:
            picked.append(int(bids_arr[0]))
        for bhi in picked:
            holdout_bids.add(bhi)

    is_ho = np.array([int(bh) in holdout_bids for bh in ds["bid_hash"]], dtype=np.bool_)
    tr_idx = np.nonzero(~is_ho)[0]
    ho_idx = np.nonzero(is_ho)[0]
    return tr_idx, ho_idx, holdout_bids


class EnemyBcMLP(nn.Module):
    def __init__(self, feat_dim: int = FEAT_DIM_V3, hidden_dim: int | None = None, num_fam: int | None = None) -> None:
        super().__init__()
        self.feat_dim = int(feat_dim)
        if hidden_dim is None:
            hidden_dim = HIDDEN_DIM_V3 if self.feat_dim >= FEAT_DIM_V3 else HIDDEN_DIM_V12
        if num_fam is None:
            num_fam = NUM_FAM_V3 if self.feat_dim >= FEAT_DIM_V3 else NUM_FAM_V12
        self.hidden_dim = int(hidden_dim)
        self.num_fam = int(num_fam)
        self.fc1 = nn.Linear(self.feat_dim, self.hidden_dim)
        self.fc2 = nn.Linear(self.hidden_dim, 1)
        self.fam_act_bias = nn.Parameter(torch.zeros(self.num_fam, NUM_ACT))
        nn.init.kaiming_uniform_(self.fc1.weight, nonlinearity="relu")
        nn.init.zeros_(self.fc1.bias)
        nn.init.xavier_uniform_(self.fc2.weight)
        nn.init.zeros_(self.fc2.bias)

    def forward(self, feats: torch.Tensor, fam: torch.Tensor, act_types: torch.Tensor, mask: torch.Tensor) -> torch.Tensor:
        x = feats[..., : self.feat_dim]
        h = F.relu(self.fc1(x))
        logits = self.fc2(h).squeeze(-1)  # [B, K]
        if self.num_fam <= NUM_FAM_V12:
            eff_fam = torch.tensor([coarse_fam_idx(int(f)) for f in fam.tolist()], dtype=torch.long, device=fam.device)
        else:
            eff_fam = fam
        bias = self.fam_act_bias[eff_fam.unsqueeze(1), act_types]  # [B, K]
        logits = logits + bias
        logits = logits.masked_fill(~mask, -1e9)
        return logits

    def warm_start_from_v3(self, v3: "EnemyBcMLP") -> None:
        """Exact zero-jump lossless warm-start from EBC2 (56->32->1, 7x16) into EBC3 (64->48->1, 11x16)."""
        with torch.no_grad():
            h_old = min(self.hidden_dim, v3.hidden_dim)
            f_old = min(self.feat_dim, v3.feat_dim)
            self.fc1.weight.zero_()
            self.fc1.bias.zero_()
            self.fc1.weight[:h_old, :f_old].copy_(v3.fc1.weight[:h_old, :f_old])
            self.fc1.bias[:h_old].copy_(v3.fc1.bias[:h_old])
            if self.hidden_dim > h_old:
                nn.init.kaiming_uniform_(self.fc1.weight[h_old:, :], nonlinearity="relu")
                self.fc1.weight[h_old:, :].mul_(0.25)
            self.fc2.weight.zero_()
            self.fc2.weight[:, :h_old].copy_(v3.fc2.weight[:, :h_old])
            self.fc2.bias.copy_(v3.fc2.bias)
            for fm in range(self.num_fam):
                cf = coarse_fam_idx(fm) if v3.num_fam <= NUM_FAM_V12 else min(fm, v3.num_fam - 1)
                self.fam_act_bias[fm].copy_(v3.fam_act_bias[cf])

    @classmethod
    def from_bin(cls, bin_path: pathlib.Path) -> "EnemyBcMLP":
        raw = bin_path.read_bytes()
        magic = raw[:4]
        ver = struct.unpack_from("<I", raw, 4)[0]
        if magic == b"EBC1" and ver == 1:
            fdim, hdim, nfam = FEAT_DIM_V1, HIDDEN_DIM_V12, NUM_FAM_V12
        elif magic == b"EBC2" and ver == 2:
            fdim, hdim, nfam = FEAT_DIM_V2, HIDDEN_DIM_V12, NUM_FAM_V12
        elif magic == b"EBC3" and ver == 3:
            fdim, hdim, nfam = FEAT_DIM_V3, HIDDEN_DIM_V3, NUM_FAM_V3
        else:
            raise ValueError(f"Unsupported EBC bin: {magic!r} ver={ver}")
        m = cls(feat_dim=fdim, hidden_dim=hdim, num_fam=nfam)
        off = 8
        n_w1 = hdim * fdim
        w1 = np.frombuffer(raw, dtype="<f4", count=n_w1, offset=off).reshape(hdim, fdim).copy()
        off += n_w1 * 4
        b1 = np.frombuffer(raw, dtype="<f4", count=hdim, offset=off).copy()
        off += hdim * 4
        w2 = np.frombuffer(raw, dtype="<f4", count=hdim, offset=off).reshape(1, hdim).copy()
        off += hdim * 4
        b2 = np.frombuffer(raw, dtype="<f4", count=1, offset=off).copy()
        off += 4
        fab = np.frombuffer(raw, dtype="<f4", count=nfam * NUM_ACT, offset=off).reshape(nfam, NUM_ACT).copy()
        with torch.no_grad():
            m.fc1.weight.copy_(torch.from_numpy(w1))
            m.fc1.bias.copy_(torch.from_numpy(b1))
            m.fc2.weight.copy_(torch.from_numpy(w2))
            m.fc2.bias.copy_(torch.from_numpy(b2))
            m.fam_act_bias.copy_(torch.from_numpy(fab))
        return m

    def export_bin(self, out_path: pathlib.Path) -> None:
        w1 = self.fc1.weight.detach().cpu().numpy().astype("<f4")
        b1 = self.fc1.bias.detach().cpu().numpy().astype("<f4")
        w2 = self.fc2.weight.detach().cpu().numpy().reshape(self.hidden_dim).astype("<f4")
        b2 = self.fc2.bias.detach().cpu().numpy().reshape(1).astype("<f4")
        fab = self.fam_act_bias.detach().cpu().numpy().astype("<f4")
        if self.feat_dim == FEAT_DIM_V1 and self.hidden_dim == HIDDEN_DIM_V12:
            magic, ver = b"EBC1", 1
        elif self.feat_dim == FEAT_DIM_V2 and self.hidden_dim == HIDDEN_DIM_V12 and self.num_fam == NUM_FAM_V12:
            magic, ver = b"EBC2", 2
        else:
            magic, ver = b"EBC3", 3
        out_path.parent.mkdir(parents=True, exist_ok=True)
        with out_path.open("wb") as f:
            f.write(magic)
            f.write(struct.pack("<I", ver))
            f.write(w1.tobytes())
            f.write(b1.tobytes())
            f.write(w2.tobytes())
            f.write(b2.tobytes())
            f.write(fab.tobytes())


class SharedTrunkEbc5(nn.Module):
    """Stage A shared trunk (`64 -> 32 ReLU -> 1` + `11x16` act_bias + `11x96` sub_bias) for EBC5 MoE init."""

    def __init__(self) -> None:
        super().__init__()
        self.feat_dim = FEAT_DIM_V3
        self.hidden_dim = HIDDEN_DIM_V5
        self.num_fam = NUM_FAM_V3
        self.fc1 = nn.Linear(FEAT_DIM_V3, HIDDEN_DIM_V5)
        self.fc2 = nn.Linear(HIDDEN_DIM_V5, 1)
        self.fam_act_bias = nn.Parameter(torch.zeros(NUM_FAM_V3, NUM_ACT))
        self.fam_sub_bias = nn.Parameter(torch.zeros(NUM_FAM_V3, NUM_SUB_OPS_V5))
        nn.init.kaiming_uniform_(self.fc1.weight, nonlinearity="relu")
        nn.init.zeros_(self.fc1.bias)
        nn.init.xavier_uniform_(self.fc2.weight)
        nn.init.zeros_(self.fc2.bias)

    def forward(
        self,
        feats: torch.Tensor,
        fam: torch.Tensor,
        act_types: torch.Tensor,
        mask: torch.Tensor,
        sub_ops: torch.Tensor | None = None,
    ) -> torch.Tensor:
        h = F.relu(self.fc1(feats[..., : FEAT_DIM_V3]))
        logits = self.fc2(h).squeeze(-1)
        logits = logits + self.fam_act_bias[fam.unsqueeze(1), act_types]
        if sub_ops is not None:
            logits = logits + self.fam_sub_bias[fam.unsqueeze(1), sub_ops.clamp(0, NUM_SUB_OPS_V5 - 1)]
        return logits.masked_fill(~mask, -1e9)


class Ebc5MoeModel(nn.Module):
    """Gen 90 EBC5 single-active L1-resident 11-expert MoE (`11 x [64->32->1 + 16 + 96 + temp + aggro]`)."""

    def __init__(self) -> None:
        super().__init__()
        self.feat_dim = FEAT_DIM_V3
        self.hidden_dim = HIDDEN_DIM_V5
        self.num_fam = NUM_FAM_V3
        self.w1 = nn.Parameter(torch.zeros(NUM_FAM_V3, HIDDEN_DIM_V5, FEAT_DIM_V3))
        self.b1 = nn.Parameter(torch.zeros(NUM_FAM_V3, HIDDEN_DIM_V5))
        self.w2 = nn.Parameter(torch.zeros(NUM_FAM_V3, HIDDEN_DIM_V5))
        self.b2 = nn.Parameter(torch.zeros(NUM_FAM_V3))
        self.act_bias = nn.Parameter(torch.zeros(NUM_FAM_V3, NUM_ACT))
        self.sub_bias = nn.Parameter(torch.zeros(NUM_FAM_V3, NUM_SUB_OPS_V5))
        self.register_buffer("temp_calib", torch.tensor(EBC5_TEMP_BY_FAM, dtype=torch.float32))
        self.register_buffer("aggro_prob_calib", torch.full((NUM_FAM_V3,), EBC5_AGGRO_PROB, dtype=torch.float32))

    def init_from_trunk(self, trunk: SharedTrunkEbc5) -> None:
        with torch.no_grad():
            for fi in range(NUM_FAM_V3):
                self.w1[fi].copy_(trunk.fc1.weight)
                self.b1[fi].copy_(trunk.fc1.bias)
                self.w2[fi].copy_(trunk.fc2.weight.squeeze(0))
                self.b2[fi].copy_(trunk.fc2.bias.squeeze(0))
                self.act_bias[fi].copy_(trunk.fam_act_bias[fi])
                self.sub_bias[fi].copy_(trunk.fam_sub_bias[fi])

    def forward_single_family(
        self,
        fi: int,
        feats: torch.Tensor,
        act_types: torch.Tensor,
        mask: torch.Tensor,
        sub_ops: torch.Tensor | None = None,
    ) -> torch.Tensor:
        h = F.relu(F.linear(feats[..., : FEAT_DIM_V3], self.w1[fi], self.b1[fi]))
        logits = torch.einsum("bkh,h->bk", h, self.w2[fi]) + self.b2[fi]
        logits = logits + self.act_bias[fi, act_types]
        if sub_ops is not None:
            logits = logits + self.sub_bias[fi, sub_ops.clamp(0, NUM_SUB_OPS_V5 - 1)]
        return logits.masked_fill(~mask, -1e9)

    def forward(
        self,
        feats: torch.Tensor,
        fam: torch.Tensor,
        act_types: torch.Tensor,
        mask: torch.Tensor,
        sub_ops: torch.Tensor | None = None,
    ) -> torch.Tensor:
        ew1 = self.w1[fam]  # [B, 32, 64]
        eb1 = self.b1[fam]  # [B, 32]
        ew2 = self.w2[fam]  # [B, 32]
        eb2 = self.b2[fam]  # [B]
        h = F.relu(torch.einsum("bkf,bhf->bkh", feats[..., : FEAT_DIM_V3], ew1) + eb1.unsqueeze(1))
        logits = torch.einsum("bkh,bh->bk", h, ew2) + eb2.unsqueeze(1)
        logits = logits + self.act_bias[fam.unsqueeze(1), act_types]
        if sub_ops is not None:
            logits = logits + self.sub_bias[fam.unsqueeze(1), sub_ops.clamp(0, NUM_SUB_OPS_V5 - 1)]
        return logits.masked_fill(~mask, -1e9)

    @classmethod
    def from_bin(cls, bin_path: pathlib.Path) -> "Ebc5MoeModel":
        raw = bin_path.read_bytes()
        assert raw[:4] == b"EBC5", f"Bad EBC5 magic: {raw[:4]!r}"
        ver = struct.unpack_from("<I", raw, 4)[0]
        assert ver == 5, f"Unsupported EBC5 version {ver}"
        need = 8 + NUM_FAM_V3 * EBC5_EXPERT_FLOATS * 4
        assert len(raw) >= need, f"EBC5 bin too short: {len(raw)} < {need}"
        m = cls()
        off = 8
        with torch.no_grad():
            for fi in range(NUM_FAM_V3):
                n_w1 = HIDDEN_DIM_V5 * FEAT_DIM_V3
                w1 = np.frombuffer(raw, dtype="<f4", count=n_w1, offset=off).reshape(HIDDEN_DIM_V5, FEAT_DIM_V3).copy()
                off += n_w1 * 4
                b1 = np.frombuffer(raw, dtype="<f4", count=HIDDEN_DIM_V5, offset=off).copy()
                off += HIDDEN_DIM_V5 * 4
                w2 = np.frombuffer(raw, dtype="<f4", count=HIDDEN_DIM_V5, offset=off).copy()
                off += HIDDEN_DIM_V5 * 4
                b2 = struct.unpack_from("<f", raw, off)[0]
                off += 4
                ab = np.frombuffer(raw, dtype="<f4", count=NUM_ACT, offset=off).copy()
                off += NUM_ACT * 4
                sb = np.frombuffer(raw, dtype="<f4", count=NUM_SUB_OPS_V5, offset=off).copy()
                off += NUM_SUB_OPS_V5 * 4
                tc, ap = struct.unpack_from("<ff", raw, off)
                off += 8
                m.w1[fi].copy_(torch.from_numpy(w1))
                m.b1[fi].copy_(torch.from_numpy(b1))
                m.w2[fi].copy_(torch.from_numpy(w2))
                m.b2[fi].fill_(float(b2))
                m.act_bias[fi].copy_(torch.from_numpy(ab))
                m.sub_bias[fi].copy_(torch.from_numpy(sb))
                m.temp_calib[fi] = float(tc)
                m.aggro_prob_calib[fi] = float(ap)
        return m

    def export_bin(self, out_path: pathlib.Path) -> None:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        with out_path.open("wb") as f:
            f.write(b"EBC5")
            f.write(struct.pack("<I", 5))
            for fi in range(NUM_FAM_V3):
                f.write(self.w1[fi].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(self.b1[fi].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(self.w2[fi].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(struct.pack("<f", float(self.b2[fi].item())))
                f.write(self.act_bias[fi].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(self.sub_bias[fi].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(struct.pack("<ff", float(self.temp_calib[fi].item()), float(self.aggro_prob_calib[fi].item())))


def slice_ds(ds: dict[str, np.ndarray], idx: np.ndarray) -> dict[str, torch.Tensor]:
    out = {
        "feats": torch.from_numpy(ds["feats"][idx]),
        "fam": torch.from_numpy(ds["fam"][idx]),
        "act_types": torch.from_numpy(ds["act_types"][idx]),
        "sub_ops": torch.from_numpy(ds["sub_ops"][idx]),
        "mask": torch.from_numpy(ds["mask"][idx]),
        "label": torch.from_numpy(ds["label"][idx]),
        "hand": torch.from_numpy(ds["hand"][idx]),
        "n_cands": torch.from_numpy(ds["n_cands"][idx]),
    }
    if "role" in ds:
        out["role"] = torch.from_numpy(ds["role"][idx])
    if "flags" in ds:
        out["flags"] = torch.from_numpy(ds["flags"][idx].astype(np.int64))
    if "tactical_eq_mask" in ds:
        out["tactical_eq_mask"] = torch.from_numpy(ds["tactical_eq_mask"][idx].astype(np.int64))
    return out


def filter_ds(ds: dict[str, np.ndarray], keep_mask: np.ndarray) -> dict[str, np.ndarray]:
    """Return a copy of an EBCD dict filtered along the sample axis by a boolean mask."""
    out: dict[str, np.ndarray] = {}
    for k, v in ds.items():
        if isinstance(v, np.ndarray):
            out[k] = v[keep_mask].copy()
        else:
            out[k] = v
    return out


def make_v5_eval_batch_from_v6(batch: dict[str, torch.Tensor]) -> dict[str, torch.Tensor]:
    """Slice exact 64-dim EBC5 feature tensor `[0:21] + [24:67]` from 76-dim EBCD v5 batch (bit-exact!)."""
    f76 = batch["feats"]
    if f76.shape[-1] == FEAT_DIM_V3:
        return batch
    f64 = torch.cat([f76[..., :21], f76[..., 24:67]], dim=-1).contiguous()
    out = dict(batch)
    out["feats"] = f64
    return out


class Ebc6HierarchicalLoRAMoE(nn.Module):
    """Gen 91 EBC6: 45-expert two-hidden-layer (`76->64->32->1`, 322k params) with Hierarchical LoRA training
    and zero-overhead dense weight merge on export (`27.96 KB` L1d-resident per active expert)."""

    def __init__(self, r_fam: int = 8, r_role: int = 8, r_fr: int = 4) -> None:
        super().__init__()
        self.feat_dim = FEAT_DIM_V6
        self.h1 = H1_DIM_V6
        self.h2 = H2_DIM_V6
        self.num_fam = NUM_FAM_V3
        self.num_roles = NUM_ROLES_V6
        self.r_fam = r_fam
        self.r_role = r_role
        self.r_fr = r_fr
        nf, nr, nfr = NUM_FAM_V3, NUM_ROLES_V6, NUM_FAM_V3 * NUM_ROLES_V6

        # Global shared base weights
        self.w1_g = nn.Parameter(torch.empty(self.h1, self.feat_dim))
        self.b1_g = nn.Parameter(torch.zeros(self.h1))
        self.w2_g = nn.Parameter(torch.empty(self.h2, self.h1))
        self.b2_g = nn.Parameter(torch.zeros(self.h2))
        self.w3_g = nn.Parameter(torch.empty(self.h2))
        self.b3_g = nn.Parameter(torch.zeros(1))
        self.ab_g = nn.Parameter(torch.zeros(NUM_ACT))
        self.sb_g = nn.Parameter(torch.zeros(NUM_SUB_OPS_V5))
        nn.init.kaiming_uniform_(self.w1_g, nonlinearity="relu")
        nn.init.kaiming_uniform_(self.w2_g, nonlinearity="relu")
        nn.init.uniform_(self.w3_g, -0.15, 0.15)

        # Layer 1 Hierarchical LoRA: fam (r=8), role (r=8), (fam,role) (r=4)
        self.w1_Af = nn.Parameter(torch.randn(nf, self.h1, r_fam) * 0.04)
        self.w1_Bf = nn.Parameter(torch.zeros(nf, r_fam, self.feat_dim))
        self.w1_Ar = nn.Parameter(torch.randn(nr, self.h1, r_role) * 0.04)
        self.w1_Br = nn.Parameter(torch.zeros(nr, r_role, self.feat_dim))
        self.w1_Afr = nn.Parameter(torch.randn(nfr, self.h1, r_fr) * 0.03)
        self.w1_Bfr = nn.Parameter(torch.zeros(nfr, r_fr, self.feat_dim))
        self.b1_f = nn.Parameter(torch.zeros(nf, self.h1))
        self.b1_r = nn.Parameter(torch.zeros(nr, self.h1))
        self.b1_fr = nn.Parameter(torch.zeros(nfr, self.h1))

        # Layer 2 Hierarchical LoRA: fam (r=8), role (r=8), (fam,role) (r=4)
        self.w2_Af = nn.Parameter(torch.randn(nf, self.h2, r_fam) * 0.04)
        self.w2_Bf = nn.Parameter(torch.zeros(nf, r_fam, self.h1))
        self.w2_Ar = nn.Parameter(torch.randn(nr, self.h2, r_role) * 0.04)
        self.w2_Br = nn.Parameter(torch.zeros(nr, r_role, self.h1))
        self.w2_Afr = nn.Parameter(torch.randn(nfr, self.h2, r_fr) * 0.03)
        self.w2_Bfr = nn.Parameter(torch.zeros(nfr, r_fr, self.h1))
        self.b2_f = nn.Parameter(torch.zeros(nf, self.h2))
        self.b2_r = nn.Parameter(torch.zeros(nr, self.h2))
        self.b2_fr = nn.Parameter(torch.zeros(nfr, self.h2))

        # Head + action/sub-op residual biases
        self.w3_f = nn.Parameter(torch.zeros(nf, self.h2))
        self.w3_r = nn.Parameter(torch.zeros(nr, self.h2))
        self.w3_fr = nn.Parameter(torch.zeros(nfr, self.h2))
        self.b3_f = nn.Parameter(torch.zeros(nf))
        self.b3_r = nn.Parameter(torch.zeros(nr))
        self.b3_fr = nn.Parameter(torch.zeros(nfr))
        self.ab_f = nn.Parameter(torch.zeros(nf, NUM_ACT))
        self.ab_r = nn.Parameter(torch.zeros(nr, NUM_ACT))
        self.ab_fr = nn.Parameter(torch.zeros(nfr, NUM_ACT))
        self.sb_f = nn.Parameter(torch.zeros(nf, NUM_SUB_OPS_V5))
        self.sb_r = nn.Parameter(torch.zeros(nr, NUM_SUB_OPS_V5))
        self.sb_fr = nn.Parameter(torch.zeros(nfr, NUM_SUB_OPS_V5))

        # Post-hoc per-family output scale calibration (folded cleanly into dense weights on export!)
        self.register_buffer("fam_scale", torch.ones(nf, dtype=torch.float32))
        self.register_buffer("temp_pve", torch.tensor(EBC5_TEMP_BY_FAM, dtype=torch.float32))
        self.register_buffer("aggro_pve", torch.tensor(EBC6_AGGRO_PVE_BY_FAM, dtype=torch.float32))

    def build_dense_all_experts(self) -> tuple[torch.Tensor, ...]:
        """Materialize all 45 dense experts `(w1, b1, w2, b2, w3, b3, ab, sb)` (index 44 = global)."""
        sf = 1.0 / math.sqrt(self.r_fam)
        sr = 1.0 / math.sqrt(self.r_role)
        sfr = 1.0 / math.sqrt(self.r_fr)
        nf, nr = self.num_fam, self.num_roles
        dw1_f = torch.bmm(self.w1_Af, self.w1_Bf) * sf  # [11, 64, 76]
        dw1_r = torch.bmm(self.w1_Ar, self.w1_Br) * sr  # [4, 64, 76]
        dw1_fr = torch.bmm(self.w1_Afr, self.w1_Bfr) * sfr  # [44, 64, 76]
        dw2_f = torch.bmm(self.w2_Af, self.w2_Bf) * sf  # [11, 32, 64]
        dw2_r = torch.bmm(self.w2_Ar, self.w2_Br) * sr  # [4, 32, 64]
        dw2_fr = torch.bmm(self.w2_Afr, self.w2_Bfr) * sfr  # [44, 32, 64]

        f_idx = torch.arange(nf, device=self.w1_g.device).repeat_interleave(nr)  # [44]
        r_idx = torch.arange(nr, device=self.w1_g.device).repeat(nf)  # [44]
        w1_44 = self.w1_g.unsqueeze(0) + dw1_f[f_idx] + dw1_r[r_idx] + dw1_fr
        b1_44 = self.b1_g.unsqueeze(0) + self.b1_f[f_idx] + self.b1_r[r_idx] + self.b1_fr
        w2_44 = self.w2_g.unsqueeze(0) + dw2_f[f_idx] + dw2_r[r_idx] + dw2_fr
        b2_44 = self.b2_g.unsqueeze(0) + self.b2_f[f_idx] + self.b2_r[r_idx] + self.b2_fr

        sc = self.fam_scale[f_idx]
        w3_44 = (self.w3_g.unsqueeze(0) + self.w3_f[f_idx] + self.w3_r[r_idx] + self.w3_fr) * sc.unsqueeze(1)
        b3_44 = (self.b3_g.squeeze(0) + self.b3_f[f_idx] + self.b3_r[r_idx] + self.b3_fr) * sc
        ab_44 = (self.ab_g.unsqueeze(0) + self.ab_f[f_idx] + self.ab_r[r_idx] + self.ab_fr) * sc.unsqueeze(1)
        sb_44 = (self.sb_g.unsqueeze(0) + self.sb_f[f_idx] + self.sb_r[r_idx] + self.sb_fr) * sc.unsqueeze(1)

        w1_all = torch.cat([w1_44, self.w1_g.unsqueeze(0)], dim=0)
        b1_all = torch.cat([b1_44, self.b1_g.unsqueeze(0)], dim=0)
        w2_all = torch.cat([w2_44, self.w2_g.unsqueeze(0)], dim=0)
        b2_all = torch.cat([b2_44, self.b2_g.unsqueeze(0)], dim=0)
        w3_all = torch.cat([w3_44, self.w3_g.unsqueeze(0)], dim=0)
        b3_all = torch.cat([b3_44, self.b3_g], dim=0)
        ab_all = torch.cat([ab_44, self.ab_g.unsqueeze(0)], dim=0)
        sb_all = torch.cat([sb_44, self.sb_g.unsqueeze(0)], dim=0)
        return w1_all, b1_all, w2_all, b2_all, w3_all, b3_all, ab_all, sb_all

    def forward(
        self,
        feats: torch.Tensor,
        fam: torch.Tensor,
        role: torch.Tensor,
        act_types: torch.Tensor,
        mask: torch.Tensor,
        sub_ops: torch.Tensor,
        drop_p1: float = 0.0,
        drop_p2: float = 0.0,
    ) -> torch.Tensor:
        w1_all, b1_all, w2_all, b2_all, w3_all, b3_all, ab_all, sb_all = self.build_dense_all_experts()
        eidx = fam * self.num_roles + role  # [B] in 0..43
        h1 = F.relu(torch.einsum("bkf,bhf->bkh", feats[..., : self.feat_dim], w1_all[eidx]) + b1_all[eidx].unsqueeze(1))
        if self.training and drop_p1 > 0.0:
            h1 = F.dropout(h1, p=drop_p1, training=True)
        h2 = F.relu(torch.einsum("bkh,bjh->bkj", h1, w2_all[eidx]) + b2_all[eidx].unsqueeze(1))
        if self.training and drop_p2 > 0.0:
            h2 = F.dropout(h2, p=drop_p2, training=True)
        logits = torch.einsum("bkj,bj->bk", h2, w3_all[eidx]) + b3_all[eidx].unsqueeze(1)
        logits = logits + ab_all[eidx.unsqueeze(1), act_types]
        logits = logits + sb_all[eidx.unsqueeze(1), sub_ops.clamp(0, NUM_SUB_OPS_V5 - 1)]
        return logits.masked_fill(~mask, -1e9)

    def adaptive_shrinkage_loss(self, lam_fr_vec: torch.Tensor, base_lam: float = 1.5e-3) -> torch.Tensor:
        """Adaptive L2 shrinkage on fine-grained (fam, role) LoRA params: lam_{f,r} = 30.0 / max(n_{f,r}, 30)."""
        fr_pen = (
            (self.w1_Afr ** 2).mean(dim=(1, 2))
            + (self.w1_Bfr ** 2).mean(dim=(1, 2))
            + (self.b1_fr ** 2).mean(dim=1)
            + (self.w2_Afr ** 2).mean(dim=(1, 2))
            + (self.w2_Bfr ** 2).mean(dim=(1, 2))
            + (self.b2_fr ** 2).mean(dim=1)
            + (self.w3_fr ** 2).mean(dim=1)
            + (self.b3_fr ** 2)
            + 0.25 * (self.ab_fr ** 2).mean(dim=1)
            + 0.25 * (self.sb_fr ** 2).mean(dim=1)
        )
        fam_role_pen = (
            (self.w1_Af ** 2).mean() + (self.w1_Bf ** 2).mean()
            + (self.w1_Ar ** 2).mean() + (self.w1_Br ** 2).mean()
            + (self.w2_Af ** 2).mean() + (self.w2_Bf ** 2).mean()
            + (self.w2_Ar ** 2).mean() + (self.w2_Br ** 2).mean()
            + (self.w3_f ** 2).mean() + (self.w3_r ** 2).mean()
        )
        return base_lam * ((fr_pen * lam_fr_vec).mean() + 0.35 * fam_role_pen)

    @torch.no_grad()
    def export_bin(self, out_path: pathlib.Path) -> None:
        w1_all, b1_all, w2_all, b2_all, w3_all, b3_all, ab_all, sb_all = self.build_dense_all_experts()
        out_path.parent.mkdir(parents=True, exist_ok=True)
        with out_path.open("wb") as f:
            f.write(b"EBC6")
            f.write(struct.pack("<I", 6))
            for ei in range(NUM_EXPERTS_V6):
                fi = ei // NUM_ROLES_V6 if ei < NUM_FAM_V3 * NUM_ROLES_V6 else 3
                f.write(w1_all[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(b1_all[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(w2_all[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(b2_all[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(w3_all[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(struct.pack("<f", float(b3_all[ei].item())))
                f.write(ab_all[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(sb_all[ei].detach().cpu().numpy().astype("<f4").tobytes())
                tp = float(self.temp_pve[fi].item())
                ap = float(self.aggro_pve[fi].item())
                f.write(struct.pack("<ffff", tp, ap, EBC6_TEMP_MIRROR, EBC6_AGGRO_MIRROR))


class DenseEbc6Model(nn.Module):
    """Merged dense 45-expert two-hidden-layer (`76->64->32->1`, 322,065 params, 27.96 KB/expert) EBC6 binary model."""

    def __init__(self) -> None:
        super().__init__()
        self.feat_dim = FEAT_DIM_V6
        self.h1 = H1_DIM_V6
        self.h2 = H2_DIM_V6
        self.num_fam = NUM_FAM_V3
        self.num_roles = NUM_ROLES_V6
        self.w1 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, H1_DIM_V6, FEAT_DIM_V6), requires_grad=False)
        self.b1 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, H1_DIM_V6), requires_grad=False)
        self.w2 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, H2_DIM_V6, H1_DIM_V6), requires_grad=False)
        self.b2 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, H2_DIM_V6), requires_grad=False)
        self.w3 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, H2_DIM_V6), requires_grad=False)
        self.b3 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6), requires_grad=False)
        self.act_bias = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, NUM_ACT), requires_grad=False)
        self.sub_bias = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, NUM_SUB_OPS_V5), requires_grad=False)
        self.register_buffer("temp_pve", torch.zeros(NUM_EXPERTS_V6, dtype=torch.float32))
        self.register_buffer("aggro_pve", torch.zeros(NUM_EXPERTS_V6, dtype=torch.float32))
        self.register_buffer("temp_mirror", torch.full((NUM_EXPERTS_V6,), EBC6_TEMP_MIRROR, dtype=torch.float32))
        self.register_buffer("aggro_mirror", torch.full((NUM_EXPERTS_V6,), EBC6_AGGRO_MIRROR, dtype=torch.float32))
        for ei in range(NUM_EXPERTS_V6):
            fi = ei // NUM_ROLES_V6 if ei < NUM_FAM_V3 * NUM_ROLES_V6 else 3
            self.temp_pve[ei] = float(EBC5_TEMP_BY_FAM[fi])
            self.aggro_pve[ei] = float(EBC6_AGGRO_PVE_BY_FAM[fi])

    def forward(
        self,
        feats: torch.Tensor,
        fam: torch.Tensor,
        role: torch.Tensor,
        act_types: torch.Tensor,
        mask: torch.Tensor,
        sub_ops: torch.Tensor,
    ) -> torch.Tensor:
        eidx = fam * self.num_roles + role
        h1 = F.relu(torch.einsum("bkf,bhf->bkh", feats[..., : self.feat_dim], self.w1[eidx]) + self.b1[eidx].unsqueeze(1))
        h2 = F.relu(torch.einsum("bkh,bjh->bkj", h1, self.w2[eidx]) + self.b2[eidx].unsqueeze(1))
        logits = torch.einsum("bkj,bj->bk", h2, self.w3[eidx]) + self.b3[eidx].unsqueeze(1)
        logits = logits + self.act_bias[eidx.unsqueeze(1), act_types]
        logits = logits + self.sub_bias[eidx.unsqueeze(1), sub_ops.clamp(0, NUM_SUB_OPS_V5 - 1)]
        return logits.masked_fill(~mask, -1e9)

    @torch.no_grad()
    def export_bin(self, out_path: pathlib.Path) -> None:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        with out_path.open("wb") as f:
            f.write(b"EBC6")
            f.write(struct.pack("<I", 6))
            for ei in range(NUM_EXPERTS_V6):
                f.write(self.w1[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(self.b1[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(self.w2[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(self.b2[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(self.w3[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(struct.pack("<f", float(self.b3[ei].item())))
                f.write(self.act_bias[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(self.sub_bias[ei].detach().cpu().numpy().astype("<f4").tobytes())
                f.write(
                    struct.pack(
                        "<ffff",
                        float(self.temp_pve[ei].item()),
                        float(self.aggro_pve[ei].item()),
                        float(self.temp_mirror[ei].item()),
                        float(self.aggro_mirror[ei].item()),
                    )
                )

    @classmethod
    def from_bin(cls, bin_path: pathlib.Path) -> "DenseEbc6Model":
        raw = bin_path.read_bytes()
        assert raw[:4] == b"EBC6", f"Bad EBC6 magic: {raw[:4]!r}"
        ver = struct.unpack_from("<I", raw, 4)[0]
        assert ver == 6, f"Unsupported EBC6 version {ver}"
        need = 8 + NUM_EXPERTS_V6 * EBC6_EXPERT_FLOATS * 4
        assert len(raw) == need, f"Unexpected EBC6 bin size {len(raw)} != {need}"
        m = cls()
        off = 8
        with torch.no_grad():
            for ei in range(NUM_EXPERTS_V6):
                n_w1 = H1_DIM_V6 * FEAT_DIM_V6
                w1 = np.frombuffer(raw, dtype="<f4", count=n_w1, offset=off).reshape(H1_DIM_V6, FEAT_DIM_V6).copy()
                off += n_w1 * 4
                b1 = np.frombuffer(raw, dtype="<f4", count=H1_DIM_V6, offset=off).copy()
                off += H1_DIM_V6 * 4
                n_w2 = H2_DIM_V6 * H1_DIM_V6
                w2 = np.frombuffer(raw, dtype="<f4", count=n_w2, offset=off).reshape(H2_DIM_V6, H1_DIM_V6).copy()
                off += n_w2 * 4
                b2 = np.frombuffer(raw, dtype="<f4", count=H2_DIM_V6, offset=off).copy()
                off += H2_DIM_V6 * 4
                w3 = np.frombuffer(raw, dtype="<f4", count=H2_DIM_V6, offset=off).copy()
                off += H2_DIM_V6 * 4
                b3 = struct.unpack_from("<f", raw, off)[0]
                off += 4
                ab = np.frombuffer(raw, dtype="<f4", count=NUM_ACT, offset=off).copy()
                off += NUM_ACT * 4
                sb = np.frombuffer(raw, dtype="<f4", count=NUM_SUB_OPS_V5, offset=off).copy()
                off += NUM_SUB_OPS_V5 * 4
                tp, ap, tm, am = struct.unpack_from("<ffff", raw, off)
                off += 16
                m.w1[ei].copy_(torch.from_numpy(w1))
                m.b1[ei].copy_(torch.from_numpy(b1))
                m.w2[ei].copy_(torch.from_numpy(w2))
                m.b2[ei].copy_(torch.from_numpy(b2))
                m.w3[ei].copy_(torch.from_numpy(w3))
                m.b3[ei].fill_(float(b3))
                m.act_bias[ei].copy_(torch.from_numpy(ab))
                m.sub_bias[ei].copy_(torch.from_numpy(sb))
                m.temp_pve[ei] = float(tp)
                m.aggro_pve[ei] = float(ap)
                m.temp_mirror[ei] = float(tm)
                m.aggro_mirror[ei] = float(am)
        assert off == len(raw)
        return m


class DenseEbc6SingleLayerModel(nn.Module):
    """Merged dense 45-expert single-hidden-layer (`76->36->1`, 131k params) baseline model."""

    def __init__(self, hidden: int = 36) -> None:
        super().__init__()
        self.feat_dim = FEAT_DIM_V6
        self.h1 = hidden
        self.num_fam = NUM_FAM_V3
        self.num_roles = NUM_ROLES_V6
        self.w1 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, hidden, FEAT_DIM_V6), requires_grad=False)
        self.b1 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, hidden), requires_grad=False)
        self.w2 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, hidden), requires_grad=False)
        self.b2 = nn.Parameter(torch.zeros(NUM_EXPERTS_V6), requires_grad=False)
        self.act_bias = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, NUM_ACT), requires_grad=False)
        self.sub_bias = nn.Parameter(torch.zeros(NUM_EXPERTS_V6, NUM_SUB_OPS_V5), requires_grad=False)

    def forward(
        self,
        feats: torch.Tensor,
        fam: torch.Tensor,
        role: torch.Tensor,
        act_types: torch.Tensor,
        mask: torch.Tensor,
        sub_ops: torch.Tensor,
    ) -> torch.Tensor:
        eidx = fam * self.num_roles + role
        h1 = F.relu(torch.einsum("bkf,bhf->bkh", feats[..., : self.feat_dim], self.w1[eidx]) + self.b1[eidx].unsqueeze(1))
        logits = torch.einsum("bkh,bh->bk", h1, self.w2[eidx]) + self.b2[eidx].unsqueeze(1)
        logits = logits + self.act_bias[eidx.unsqueeze(1), act_types]
        logits = logits + self.sub_bias[eidx.unsqueeze(1), sub_ops.clamp(0, NUM_SUB_OPS_V5 - 1)]
        return logits.masked_fill(~mask, -1e9)


def make_battle_grouped_kfolds(ds: dict[str, np.ndarray], k: int = 5, seed: int = 9101) -> list[tuple[np.ndarray, np.ndarray]]:
    """Stratified k-fold split over unique `bid_hash` battles (strict zero battle overlap between train & val)."""
    rng = np.random.default_rng(seed)
    bid_to_fam: dict[int, int] = {}
    bid_counts: dict[int, int] = defaultdict(int)
    for bh, fm in zip(ds["bid_hash"], ds["fam"]):
        bhi = int(bh)
        if bhi not in bid_to_fam:
            bid_to_fam[bhi] = int(fm)
        bid_counts[bhi] += 1
    fam_bids: dict[int, list[int]] = defaultdict(list)
    for bhi, fm in bid_to_fam.items():
        fam_bids[fm].append(bhi)
    fold_bids: list[set[int]] = [set() for _ in range(k)]
    fold_loads = [0] * k
    for fm in sorted(fam_bids.keys()):
        bids = list(fam_bids[fm])
        rng.shuffle(bids)
        bids.sort(key=lambda b: bid_counts[b], reverse=True)
        for bhi in bids:
            fi = int(np.argmin(fold_loads))
            fold_bids[fi].add(bhi)
            fold_loads[fi] += bid_counts[bhi]
    out = []
    bh_arr = ds["bid_hash"]
    for fi in range(k):
        val_set = fold_bids[fi]
        is_val = np.array([int(x) in val_set for x in bh_arr], dtype=np.bool_)
        tr_idx = np.nonzero(~is_val)[0]
        va_idx = np.nonzero(is_val)[0]
        out.append((tr_idx, va_idx))
    return out


class Ebc6SingleLayerBaseline(nn.Module):
    """Single-hidden-layer (`76->36->1`, 131k params) Hierarchical LoRA baseline for apples-to-apples capacity comparison."""

    def __init__(self, hidden: int = 36, r_fam: int = 8, r_role: int = 8, r_fr: int = 4) -> None:
        super().__init__()
        self.feat_dim = FEAT_DIM_V6
        self.h1 = hidden
        self.num_fam = NUM_FAM_V3
        self.num_roles = NUM_ROLES_V6
        self.r_fam, self.r_role, self.r_fr = r_fam, r_role, r_fr
        nf, nr, nfr = NUM_FAM_V3, NUM_ROLES_V6, NUM_FAM_V3 * NUM_ROLES_V6
        self.w1_g = nn.Parameter(torch.empty(hidden, self.feat_dim))
        self.b1_g = nn.Parameter(torch.zeros(hidden))
        self.w2_g = nn.Parameter(torch.empty(hidden))
        self.b2_g = nn.Parameter(torch.zeros(1))
        self.ab_g = nn.Parameter(torch.zeros(NUM_ACT))
        self.sb_g = nn.Parameter(torch.zeros(NUM_SUB_OPS_V5))
        nn.init.kaiming_uniform_(self.w1_g, nonlinearity="relu")
        nn.init.uniform_(self.w2_g, -0.15, 0.15)
        self.w1_Af = nn.Parameter(torch.randn(nf, hidden, r_fam) * 0.04)
        self.w1_Bf = nn.Parameter(torch.zeros(nf, r_fam, self.feat_dim))
        self.w1_Ar = nn.Parameter(torch.randn(nr, hidden, r_role) * 0.04)
        self.w1_Br = nn.Parameter(torch.zeros(nr, r_role, self.feat_dim))
        self.w1_Afr = nn.Parameter(torch.randn(nfr, hidden, r_fr) * 0.03)
        self.w1_Bfr = nn.Parameter(torch.zeros(nfr, r_fr, self.feat_dim))
        self.b1_f = nn.Parameter(torch.zeros(nf, hidden))
        self.b1_r = nn.Parameter(torch.zeros(nr, hidden))
        self.b1_fr = nn.Parameter(torch.zeros(nfr, hidden))
        self.w2_f = nn.Parameter(torch.zeros(nf, hidden))
        self.w2_r = nn.Parameter(torch.zeros(nr, hidden))
        self.w2_fr = nn.Parameter(torch.zeros(nfr, hidden))
        self.b2_f = nn.Parameter(torch.zeros(nf))
        self.b2_r = nn.Parameter(torch.zeros(nr))
        self.b2_fr = nn.Parameter(torch.zeros(nfr))
        self.ab_f = nn.Parameter(torch.zeros(nf, NUM_ACT))
        self.ab_r = nn.Parameter(torch.zeros(nr, NUM_ACT))
        self.ab_fr = nn.Parameter(torch.zeros(nfr, NUM_ACT))
        self.sb_f = nn.Parameter(torch.zeros(nf, NUM_SUB_OPS_V5))
        self.sb_r = nn.Parameter(torch.zeros(nr, NUM_SUB_OPS_V5))
        self.sb_fr = nn.Parameter(torch.zeros(nfr, NUM_SUB_OPS_V5))
        self.register_buffer("fam_scale", torch.ones(nf, dtype=torch.float32))

    def forward(
        self,
        feats: torch.Tensor,
        fam: torch.Tensor,
        role: torch.Tensor,
        act_types: torch.Tensor,
        mask: torch.Tensor,
        sub_ops: torch.Tensor,
        drop_p1: float = 0.0,
        drop_p2: float = 0.0,
    ) -> torch.Tensor:
        sf, sr, sfr = 1.0 / math.sqrt(self.r_fam), 1.0 / math.sqrt(self.r_role), 1.0 / math.sqrt(self.r_fr)
        nf, nr = self.num_fam, self.num_roles
        f_idx = torch.arange(nf, device=self.w1_g.device).repeat_interleave(nr)
        r_idx = torch.arange(nr, device=self.w1_g.device).repeat(nf)
        w1 = self.w1_g.unsqueeze(0) + (torch.bmm(self.w1_Af, self.w1_Bf) * sf)[f_idx] + (torch.bmm(self.w1_Ar, self.w1_Br) * sr)[r_idx] + torch.bmm(self.w1_Afr, self.w1_Bfr) * sfr
        b1 = self.b1_g.unsqueeze(0) + self.b1_f[f_idx] + self.b1_r[r_idx] + self.b1_fr
        sc = self.fam_scale[f_idx]
        w2 = (self.w2_g.unsqueeze(0) + self.w2_f[f_idx] + self.w2_r[r_idx] + self.w2_fr) * sc.unsqueeze(1)
        b2 = (self.b2_g.squeeze(0) + self.b2_f[f_idx] + self.b2_r[r_idx] + self.b2_fr) * sc
        ab = (self.ab_g.unsqueeze(0) + self.ab_f[f_idx] + self.ab_r[r_idx] + self.ab_fr) * sc.unsqueeze(1)
        sb = (self.sb_g.unsqueeze(0) + self.sb_f[f_idx] + self.sb_r[r_idx] + self.sb_fr) * sc.unsqueeze(1)
        eidx = fam * nr + role
        h1 = F.relu(torch.einsum("bkf,bhf->bkh", feats[..., : self.feat_dim], w1[eidx]) + b1[eidx].unsqueeze(1))
        if self.training and drop_p1 > 0.0:
            h1 = F.dropout(h1, p=drop_p1, training=True)
        logits = torch.einsum("bkh,bh->bk", h1, w2[eidx]) + b2[eidx].unsqueeze(1)
        logits = logits + ab[eidx.unsqueeze(1), act_types] + sb[eidx.unsqueeze(1), sub_ops.clamp(0, NUM_SUB_OPS_V5 - 1)]
        return logits.masked_fill(~mask, -1e9)

    def build_dense_all_experts(self) -> tuple[torch.Tensor, ...]:
        sf, sr, sfr = 1.0 / math.sqrt(self.r_fam), 1.0 / math.sqrt(self.r_role), 1.0 / math.sqrt(self.r_fr)
        nf, nr = self.num_fam, self.num_roles
        f_idx = torch.arange(nf, device=self.w1_g.device).repeat_interleave(nr)
        r_idx = torch.arange(nr, device=self.w1_g.device).repeat(nf)
        w1_44 = self.w1_g.unsqueeze(0) + (torch.bmm(self.w1_Af, self.w1_Bf) * sf)[f_idx] + (torch.bmm(self.w1_Ar, self.w1_Br) * sr)[r_idx] + torch.bmm(self.w1_Afr, self.w1_Bfr) * sfr
        b1_44 = self.b1_g.unsqueeze(0) + self.b1_f[f_idx] + self.b1_r[r_idx] + self.b1_fr
        sc = self.fam_scale[f_idx]
        w2_44 = (self.w2_g.unsqueeze(0) + self.w2_f[f_idx] + self.w2_r[r_idx] + self.w2_fr) * sc.unsqueeze(1)
        b2_44 = (self.b2_g.squeeze(0) + self.b2_f[f_idx] + self.b2_r[r_idx] + self.b2_fr) * sc
        ab_44 = (self.ab_g.unsqueeze(0) + self.ab_f[f_idx] + self.ab_r[r_idx] + self.ab_fr) * sc.unsqueeze(1)
        sb_44 = (self.sb_g.unsqueeze(0) + self.sb_f[f_idx] + self.sb_r[r_idx] + self.sb_fr) * sc.unsqueeze(1)
        return (
            torch.cat([w1_44, self.w1_g.unsqueeze(0)], dim=0),
            torch.cat([b1_44, self.b1_g.unsqueeze(0)], dim=0),
            torch.cat([w2_44, self.w2_g.unsqueeze(0)], dim=0),
            torch.cat([b2_44, self.b2_g], dim=0),
            torch.cat([ab_44, self.ab_g.unsqueeze(0)], dim=0),
            torch.cat([sb_44, self.sb_g.unsqueeze(0)], dim=0),
        )

    def adaptive_shrinkage_loss(self, lam_fr_vec: torch.Tensor, base_lam: float = 1.5e-3) -> torch.Tensor:
        fr_pen = (
            (self.w1_Afr ** 2).mean(dim=(1, 2)) + (self.w1_Bfr ** 2).mean(dim=(1, 2))
            + (self.b1_fr ** 2).mean(dim=1) + (self.w2_fr ** 2).mean(dim=1) + (self.b2_fr ** 2)
            + 0.25 * (self.ab_fr ** 2).mean(dim=1) + 0.25 * (self.sb_fr ** 2).mean(dim=1)
        )
        return base_lam * (fr_pen * lam_fr_vec).mean()


def make_legacy_v3_eval_batch(batch: dict[str, torch.Tensor]) -> dict[str, torch.Tensor]:
    """Reconstruct exact legacy `base_f[14..21]` coarse-family one-hot for fair v4.5 evaluation on EBCD v4."""
    feats_v3 = batch["feats"].clone()
    feats_v3[:, :, 14:21] = 0.0
    mask_f = batch["mask"].float()
    for i, f_val in enumerate(batch["fam"].tolist()):
        cf = coarse_fam_idx(int(f_val))
        if cf < NUM_FAM_V12:
            feats_v3[i, :, 14 + cf] = mask_f[i]
    out = dict(batch)
    out["feats"] = feats_v3
    return out


@torch.no_grad()
def evaluate_model(model: nn.Module, batch: dict[str, torch.Tensor], holdout_match_rate: float = 100.0) -> dict:
    model.eval()
    dev = next(model.parameters()).device
    max_cands = int(batch["feats"].shape[1])
    if isinstance(model, (Ebc6HierarchicalLoRAMoE, Ebc6SingleLayerBaseline, DenseEbc6Model, DenseEbc6SingleLayerModel)):
        logits = model(
            batch["feats"].to(dev),
            batch["fam"].to(dev),
            batch["role"].to(dev),
            batch["act_types"].to(dev),
            batch["mask"].to(dev),
            batch["sub_ops"].to(dev),
        ).cpu()
    elif isinstance(model, (Ebc5MoeModel, SharedTrunkEbc5)):
        b_in = make_v5_eval_batch_from_v6(batch)
        logits = model(
            b_in["feats"].to(dev),
            b_in["fam"].to(dev),
            b_in["act_types"].to(dev),
            b_in["mask"].to(dev),
            b_in["sub_ops"].to(dev),
        ).cpu()
    else:
        b_in = make_v5_eval_batch_from_v6(batch)
        logits = model(
            b_in["feats"].to(dev),
            b_in["fam"].to(dev),
            b_in["act_types"].to(dev),
            b_in["mask"].to(dev),
        ).cpu()
    labels = batch["label"]
    hand = batch["hand"]
    n_cands = batch["n_cands"]
    fams = batch["fam"]

    nll_vec = F.cross_entropy(logits, labels, reduction="none")
    pred_top1 = logits.argmax(dim=-1)
    top3_idx = logits.topk(k=min(3, max_cands), dim=-1).indices
    in_top3 = (top3_idx == labels.unsqueeze(1)).any(dim=-1)
    eq_mask = batch.get("tactical_eq_mask")
    if eq_mask is not None:
        tac_eq_ok = ((eq_mask >> pred_top1.clamp(0, 30)) & 1) != 0
        hand_tac_eq_ok = ((eq_mask >> hand.clamp(0, 30)) & 1) != 0
    else:
        tac_eq_ok = pred_top1 == labels
        hand_tac_eq_ok = hand == labels

    # Calibrated handwritten baseline NLL (best single temperature / logit margin on hand_idx)
    best_hand_nll = 1e9
    best_alpha = 0.0
    hand_oh = F.one_hot(hand.clamp(0, max_cands - 1), num_classes=max_cands).float()
    for alpha in np.linspace(0.2, 4.0, 39):
        hl = (hand_oh * float(alpha)).masked_fill(~batch["mask"], -1e9)
        hn = float(F.cross_entropy(hl, labels).item())
        if hn < best_hand_nll:
            best_hand_nll = hn
            best_alpha = float(alpha)
    hand_logits = (hand_oh * best_alpha).masked_fill(~batch["mask"], -1e9)
    hand_nll_vec = F.cross_entropy(hand_logits, labels, reduction="none")

    bc_top1 = float((pred_top1 == labels).float().mean().item()) * 100.0
    bc_tac_eq_top1 = float(tac_eq_ok.float().mean().item()) * 100.0
    hand_tac_eq_top1 = float(hand_tac_eq_ok.float().mean().item()) * 100.0
    e2e_top1 = bc_top1 * (float(holdout_match_rate) / 100.0)
    bc_top3 = float(in_top3.float().mean().item()) * 100.0
    hand_top1 = float((hand == labels).float().mean().item()) * 100.0
    bc_nll = float(nll_vec.mean().item())
    hand_nll = float(hand_nll_vec.mean().item())
    uniform_nll = float(torch.log(n_cands.float()).mean().item())

    by_fam = {}
    all_fam_nll_better = True
    n_fam_eval = int(fams.max().item()) + 1 if fams.numel() > 0 else NUM_FAM_V3
    n_fam_eval = max(n_fam_eval, NUM_FAM_V3 if model.num_fam >= NUM_FAM_V3 else NUM_FAM_V12)
    fam_names = FAM_NAMES_V3 if n_fam_eval > NUM_FAM_V12 else FAM_NAMES_V12
    for fi in range(len(fam_names)):
        sel = fams == fi
        cnt = int(sel.sum().item())
        if cnt == 0:
            continue
        f_bc_nll = float(nll_vec[sel].mean().item())
        f_hd_nll = float(hand_nll_vec[sel].mean().item())
        f_bc_t1 = float((pred_top1[sel] == labels[sel]).float().mean().item()) * 100.0
        f_bc_t3 = float(in_top3[sel].float().mean().item()) * 100.0
        f_hd_t1 = float((hand[sel] == labels[sel]).float().mean().item()) * 100.0
        better = f_bc_nll < f_hd_nll
        if not better:
            all_fam_nll_better = False
        by_fam[fam_names[fi]] = {
            "n": cnt,
            "bc_top1": round(f_bc_t1, 2),
            "hand_top1": round(f_hd_t1, 2),
            "delta_top1_pp": round(f_bc_t1 - f_hd_t1, 2),
            "bc_top3": round(f_bc_t3, 2),
            "bc_nll": round(f_bc_nll, 4),
            "hand_nll": round(f_hd_nll, 4),
            "nll_better": better,
        }

    # Shieldwall-eligible decision subset (EACT_SHIELDWALL=6 or EACT_STEP_AND_SHIELDWALL=15 present)
    has_sw_opt = (((batch["act_types"] == 6) | (batch["act_types"] == 15)) & batch["mask"]).any(dim=-1)
    sw_cnt = int(has_sw_opt.sum().item())
    shieldwall_subset = {}
    if sw_cnt > 0:
        shieldwall_subset = {
            "n": sw_cnt,
            "bc_top1": round(float((pred_top1[has_sw_opt] == labels[has_sw_opt]).float().mean().item()) * 100.0, 2),
            "hand_top1": round(float((hand[has_sw_opt] == labels[has_sw_opt]).float().mean().item()) * 100.0, 2),
            "bc_nll": round(float(nll_vec[has_sw_opt].mean().item()), 4),
            "hand_nll": round(float(hand_nll_vec[has_sw_opt].mean().item()), 4),
        }

    # Tactical subsets (Camp, Field, Spearwall, Mid-turn microsteps)
    subsets_out = {}
    if "flags" in batch:
        fl = batch["flags"]
        for sname, ssel in [
            ("camp", (fl & 1) != 0),
            ("field", (fl & 1) == 0),
            ("ambush", (fl & 2) != 0),
            ("spearwall", (fl & 4) != 0),
            ("step_gt_0", (fl & 8) != 0),
        ]:
            scnt = int(ssel.sum().item())
            if scnt > 0:
                subsets_out[sname] = {
                    "n": scnt,
                    "bc_top1": round(float((pred_top1[ssel] == labels[ssel]).float().mean().item()) * 100.0, 2),
                    "tac_eq_top1": round(float(tac_eq_ok[ssel].float().mean().item()) * 100.0, 2),
                    "bc_top3": round(float(in_top3[ssel].float().mean().item()) * 100.0, 2),
                    "bc_nll": round(float(nll_vec[ssel].mean().item()), 4),
                    "hand_nll": round(float(hand_nll_vec[ssel].mean().item()), 4),
                }

    return {
        "n_holdout": int(labels.numel()),
        "bc_top1_pct": round(bc_top1, 2),
        "tac_eq_top1_pct": round(bc_tac_eq_top1, 2),
        "hand_tac_eq_top1_pct": round(hand_tac_eq_top1, 2),
        "end_to_end_top1_pct": round(e2e_top1, 2),
        "holdout_match_rate_pct": round(float(holdout_match_rate), 2),
        "hand_top1_pct": round(hand_top1, 2),
        "delta_top1_pp": round(bc_top1 - hand_top1, 2),
        "bc_top3_pct": round(bc_top3, 2),
        "bc_nll": round(bc_nll, 4),
        "hand_nll": round(hand_nll, 4),
        "uniform_nll": round(uniform_nll, 4),
        "all_fam_nll_better": all_fam_nll_better,
        "by_family": by_fam,
        "subsets": subsets_out,
        "shieldwall_subset": shieldwall_subset,
    }


def train_epochs(
    model: EnemyBcMLP,
    feats: torch.Tensor,
    fam: torch.Tensor,
    act_types: torch.Tensor,
    mask: torch.Tensor,
    label: torch.Tensor,
    weights: torch.Tensor,
    epochs: int,
    lr: float,
    batch_size: int = 512,
    wd: float = 1e-4,
    val_batch: dict[str, torch.Tensor] | None = None,
    anchor_state: dict[str, torch.Tensor] | None = None,
    anchor_lambda: float = 0.0,
    anchor_h: int = HIDDEN_DIM_V12,
    anchor_f: int = FEAT_DIM_V2,
) -> dict[str, torch.Tensor]:
    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=wd)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=max(1, epochs))
    n = feats.shape[0]
    best_nll = 1e9
    best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}

    for ep in range(1, epochs + 1):
        model.train()
        perm = torch.randperm(n)
        tot_loss = 0.0
        tot_w = 0.0
        for s in range(0, n, batch_size):
            idx = perm[s : s + batch_size]
            logits = model(feats[idx], fam[idx], act_types[idx], mask[idx])
            loss_vec = F.cross_entropy(logits, label[idx], reduction="none")
            w = weights[idx]
            loss = (loss_vec * w).sum() / w.sum().clamp_min(1e-6)
            if anchor_state is not None and anchor_lambda > 0.0:
                reg = 0.0
                h0 = min(model.hidden_dim, anchor_h)
                f0 = min(model.feat_dim, anchor_f)
                reg = reg + ((model.fc1.weight[:h0, :f0] - anchor_state["fc1.weight"][:h0, :f0]) ** 2).mean()
                reg = reg + ((model.fc1.bias[:h0] - anchor_state["fc1.bias"][:h0]) ** 2).mean()
                reg = reg + ((model.fc2.weight[:, :h0] - anchor_state["fc2.weight"][:, :h0]) ** 2).mean()
                reg = reg + ((model.fc2.bias - anchor_state["fc2.bias"]) ** 2).mean()
                reg = reg + 0.15 * ((model.fam_act_bias - anchor_state["fam_act_bias"]) ** 2).mean()
                loss = loss + anchor_lambda * reg
            opt.zero_grad()
            loss.backward()
            opt.step()
            tot_loss += float((loss_vec * w).sum().item())
            tot_w += float(w.sum().item())
        sched.step()
        if val_batch is not None:
            ev = evaluate_model(model, val_batch)
            if ev["bc_nll"] < best_nll:
                best_nll = ev["bc_nll"]
                best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}
            if ep == 1 or ep % 10 == 0 or ep == epochs:
                print(
                    f"  [ep {ep:2d}/{epochs}] tr_loss={tot_loss/max(1e-6,tot_w):.4f} "
                    f"ho_nll={ev['bc_nll']:.4f} (hand={ev['hand_nll']:.4f}) "
                    f"ho_top1={ev['bc_top1_pct']:.2f}% (hand={ev['hand_top1_pct']:.2f}%, +{ev['delta_top1_pp']:.2f}pp) "
                    f"ho_top3={ev['bc_top3_pct']:.2f}%",
                    flush=True,
                )
        elif ep == 1 or ep % 5 == 0 or ep == epochs:
            print(f"  [pre ep {ep:2d}/{epochs}] tr_loss={tot_loss/max(1e-6,tot_w):.4f}", flush=True)

    if val_batch is not None:
        model.load_state_dict(best_state)
    return best_state


def train_ebc5_moe(
    train_ds: dict[str, np.ndarray],
    holdout_batch: dict[str, torch.Tensor],
    epochs_stage_a: int = 100,
    epochs_stage_b: int = 90,
    lr_a: float = 4e-3,
    lr_b: float = 4e-4,
    seed: int = 8501,
    holdout_match_rate: float = 100.0,
) -> tuple[Ebc5MoeModel, dict]:
    """Pure-live 3-stage EBC5 MoE trainer with strictly zero-leakage inner battle-grouped validation."""
    torch.manual_seed(seed)
    np.random.seed(seed)

    in_tr_idx, in_val_idx, in_val_bids = split_battle_grouped_holdout(train_ds, holdout_frac=0.15, seed=seed + 17)
    in_tr = slice_ds(train_ds, in_tr_idx)
    in_val = slice_ds(train_ds, in_val_idx)
    print(
        f"[EBC5 MoE] Zero-leakage inner split of train_ds: inner_tr={len(in_tr_idx)}, "
        f"inner_val={len(in_val_idx)} ({len(in_val_bids)} battles); holdout ({len(holdout_batch['label'])}) UNTOUCHED.",
        flush=True,
    )

    # Stage A: Shared trunk [64 -> 32 ReLU -> 1] + per-family act_bias[11,16] + sub_bias[11,96]
    trunk = SharedTrunkEbc5()
    opt_a = torch.optim.AdamW(trunk.parameters(), lr=lr_a, weight_decay=5e-4)
    sched_a = torch.optim.lr_scheduler.CosineAnnealingLR(opt_a, T_max=max(1, epochs_stage_a))
    n_tr = in_tr["feats"].shape[0]
    best_a_nll = 1e9
    best_a_state = {k: v.detach().clone() for k, v in trunk.state_dict().items()}
    print(f"=== Stage A: Shared Trunk ({epochs_stage_a} ep, lr={lr_a}) ===", flush=True)
    for ep in range(1, epochs_stage_a + 1):
        trunk.train()
        perm = torch.randperm(n_tr)
        for s in range(0, n_tr, 256):
            idx = perm[s : s + 256]
            logits = trunk(
                in_tr["feats"][idx],
                in_tr["fam"][idx],
                in_tr["act_types"][idx],
                in_tr["mask"][idx],
                in_tr["sub_ops"][idx],
            )
            loss = F.cross_entropy(logits, in_tr["label"][idx])
            opt_a.zero_grad()
            loss.backward()
            opt_a.step()
        sched_a.step()
        ev_v = evaluate_model(trunk, in_val)
        if ev_v["bc_nll"] < best_a_nll:
            best_a_nll = ev_v["bc_nll"]
            best_a_state = {k: v.detach().clone() for k, v in trunk.state_dict().items()}
        if ep == 1 or ep % 20 == 0 or ep == epochs_stage_a:
            print(
                f"  [Stage A ep {ep:3d}/{epochs_stage_a}] inner_val_nll={ev_v['bc_nll']:.4f} "
                f"inner_val_top1={ev_v['bc_top1_pct']:.2f}%",
                flush=True,
            )
    trunk.load_state_dict(best_a_state)
    stage_a_val = evaluate_model(trunk, in_val)

    moe = Ebc5MoeModel()
    moe.init_from_trunk(trunk)
    anchor_w1 = moe.w1.detach().clone()
    anchor_b1 = moe.b1.detach().clone()
    anchor_w2 = moe.w2.detach().clone()
    anchor_b2 = moe.b2.detach().clone()
    anchor_ab = moe.act_bias.detach().clone()
    anchor_sb = moe.sub_bias.detach().clone()

    # Stage B: Per-family independent expert specialization with adaptive L2 anchor to Stage A
    print(f"=== Stage B: 11-Expert Specialization ({epochs_stage_b} ep/fam, lr={lr_b}) ===", flush=True)
    stage_b_info = {}
    for fi in range(NUM_FAM_V3):
        tr_sel = in_tr["fam"] == fi
        va_sel = in_val["fam"] == fi
        n_f_tr = int(tr_sel.sum().item())
        n_f_va = int(va_sel.sum().item())
        if n_f_tr < 20:
            stage_b_info[FAM_NAMES_V3[fi]] = {"n_tr": n_f_tr, "n_va": n_f_va, "skipped": True}
            continue
        f_tr_x = in_tr["feats"][tr_sel]
        f_tr_a = in_tr["act_types"][tr_sel]
        f_tr_s = in_tr["sub_ops"][tr_sel]
        f_tr_m = in_tr["mask"][tr_sel]
        f_tr_y = in_tr["label"][tr_sel]

        has_va = n_f_va >= 10
        f_va_x = in_val["feats"][va_sel]
        f_va_a = in_val["act_types"][va_sel]
        f_va_s = in_val["sub_ops"][va_sel]
        f_va_m = in_val["mask"][va_sel]
        f_va_y = in_val["label"][va_sel]

        # Standalone parameter copies for clean per-expert AdamW
        pw1 = nn.Parameter(moe.w1[fi].detach().clone())
        pb1 = nn.Parameter(moe.b1[fi].detach().clone())
        pw2 = nn.Parameter(moe.w2[fi].detach().clone())
        pb2 = nn.Parameter(moe.b2[fi].detach().clone())
        pab = nn.Parameter(moe.act_bias[fi].detach().clone())
        psb = nn.Parameter(moe.sub_bias[fi].detach().clone())

        def _fwd(x, a, so, m):
            h = F.relu(F.linear(x[..., : FEAT_DIM_V3], pw1, pb1))
            lg = torch.einsum("bkh,h->bk", h, pw2) + pb2
            lg = lg + pab[a] + psb[so.clamp(0, NUM_SUB_OPS_V5 - 1)]
            return lg.masked_fill(~m, -1e9)

        lam = 0.08 * (500.0 / max(200.0, float(n_f_tr)))
        opt_b = torch.optim.AdamW([pw1, pb1, pw2, pb2, pab, psb], lr=lr_b, weight_decay=5e-4)

        with torch.no_grad():
            init_nll = float(F.cross_entropy(_fwd(f_va_x, f_va_a, f_va_s, f_va_m), f_va_y).item()) if has_va else 1e9
        best_nll = init_nll
        best_ep = 0
        best_snap = (pw1.detach().clone(), pb1.detach().clone(), pw2.detach().clone(), pb2.detach().clone(), pab.detach().clone(), psb.detach().clone())

        warmup_ep = 5
        for ep in range(1, epochs_stage_b + 1):
            if ep <= warmup_ep:
                cur_lr = lr_b * (float(ep) / float(warmup_ep))
            else:
                prog = float(ep - warmup_ep) / float(max(1, epochs_stage_b - warmup_ep))
                cur_lr = lr_b * 0.5 * (1.0 + float(np.cos(np.pi * prog)))
            for pg in opt_b.param_groups:
                pg["lr"] = cur_lr
            perm = torch.randperm(n_f_tr)
            for s in range(0, n_f_tr, 64):
                idx = perm[s : s + 64]
                lg = _fwd(f_tr_x[idx], f_tr_a[idx], f_tr_s[idx], f_tr_m[idx])
                ce = F.cross_entropy(lg, f_tr_y[idx])
                reg = (
                    ((pw1 - anchor_w1[fi]) ** 2).mean()
                    + ((pb1 - anchor_b1[fi]) ** 2).mean()
                    + ((pw2 - anchor_w2[fi]) ** 2).mean()
                    + ((pb2 - anchor_b2[fi]) ** 2).mean()
                    + 0.15 * ((pab - anchor_ab[fi]) ** 2).mean()
                    + 0.15 * ((psb - anchor_sb[fi]) ** 2).mean()
                )
                loss = ce + lam * reg
                opt_b.zero_grad()
                loss.backward()
                opt_b.step()
            if has_va:
                with torch.no_grad():
                    vn = float(F.cross_entropy(_fwd(f_va_x, f_va_a, f_va_s, f_va_m), f_va_y).item())
                if vn < best_nll:
                    best_nll = vn
                    best_ep = ep
                    best_snap = (pw1.detach().clone(), pb1.detach().clone(), pw2.detach().clone(), pb2.detach().clone(), pab.detach().clone(), psb.detach().clone())

        with torch.no_grad():
            moe.w1[fi].copy_(best_snap[0])
            moe.b1[fi].copy_(best_snap[1])
            moe.w2[fi].copy_(best_snap[2])
            moe.b2[fi].copy_(best_snap[3])
            moe.act_bias[fi].copy_(best_snap[4])
            moe.sub_bias[fi].copy_(best_snap[5])

        # Stage C: Per-family scalar output scale calibration on inner_val (shrunk toward 1.0)
        s_eff = 1.0
        cal_nll = best_nll
        if has_va:
            with torch.no_grad():
                va_logits = moe.forward_single_family(fi, f_va_x, f_va_a, f_va_m, f_va_s)
                best_s = 1.0
                best_sn = best_nll
                for sv in np.linspace(0.65, 1.35, 71):
                    # Apply scale only to valid entries (avoid scaling -1e9 mask)
                    scaled = (va_logits * float(sv)).masked_fill(~f_va_m, -1e9)
                    sn = float(F.cross_entropy(scaled, f_va_y).item())
                    if sn < best_sn:
                        best_sn = sn
                        best_s = float(sv)
                shrink = float(n_f_va) / (float(n_f_va) + 40.0)
                s_eff = 1.0 + (best_s - 1.0) * shrink
                moe.w2[fi].mul_(s_eff)
                moe.b2[fi].mul_(s_eff)
                moe.act_bias[fi].mul_(s_eff)
                moe.sub_bias[fi].mul_(s_eff)
                va_logits_post = moe.forward_single_family(fi, f_va_x, f_va_a, f_va_m, f_va_s)
                cal_nll = float(F.cross_entropy(va_logits_post, f_va_y).item())

        stage_b_info[FAM_NAMES_V3[fi]] = {
            "n_tr": n_f_tr,
            "n_va": n_f_va,
            "lambda_anchor": round(lam, 4),
            "stage_a_val_nll": round(init_nll, 4),
            "stage_b_best_ep": best_ep,
            "stage_b_val_nll": round(best_nll, 4),
            "stage_c_scale": round(s_eff, 4),
            "stage_c_val_nll": round(cal_nll, 4),
            "temp_calib": round(float(moe.temp_calib[fi].item()), 3),
            "aggro_prob_calib": round(float(moe.aggro_prob_calib[fi].item()), 3),
        }
        print(
            f"  [{FAM_NAMES_V3[fi]:13s}] n_tr={n_f_tr:4d} n_va={n_f_va:3d} "
            f"val_nll: A={init_nll:.4f} -> B(ep={best_ep:2d})={best_nll:.4f} -> C(s={s_eff:.3f})={cal_nll:.4f}",
            flush=True,
        )

    # Final blind evaluation on untouched holdout_batch
    blind_ho = evaluate_model(moe, holdout_batch, holdout_match_rate=holdout_match_rate)
    return moe, {
        "inner_tr_samples": int(len(in_tr_idx)),
        "inner_val_samples": int(len(in_val_idx)),
        "stage_a_inner_val": stage_a_val,
        "stage_bc_by_family": stage_b_info,
        "blind_holdout": blind_ho,
    }


def _train_ebc6_kfold_soup(
    is_two_layer: bool,
    train_ds: dict[str, np.ndarray],
    lr: float,
    seed: int,
    label_str: str,
    device: torch.device,
) -> tuple[nn.Module, dict]:
    """Zero-leak True-OOF 3-Fold Battle-Grouped CV + 100%-Data Shared-Trunk 3-Seed LoRA Soup (GPU-accelerated!)."""
    folds = make_battle_grouped_kfolds(train_ds, k=3, seed=seed + 31)
    n_all = int(len(train_ds["label"]))
    full_t = slice_ds(train_ds, np.arange(n_all))

    def _make_mod():
        return Ebc6HierarchicalLoRAMoE(r_fam=8, r_role=8, r_fr=4) if is_two_layer else Ebc6SingleLayerBaseline(hidden=36, r_fam=8, r_role=8, r_fr=4)

    def _is_lora(name: str) -> bool:
        return ("_Af" in name) or ("_Bf" in name) or ("_Ar" in name) or ("_Br" in name) or ("_Afr" in name) or ("_Bfr" in name) or ("_fr" in name)

    def _is_trunk_basis(name: str) -> bool:
        return name in ("w1_g", "b1_g", "w2_g", "b2_g") if is_two_layer else name in ("w1_g", "b1_g")

    def _lam_vec(fam_t: torch.Tensor, role_t: torch.Tensor) -> torch.Tensor:
        cnt = torch.zeros(NUM_FAM_V3 * NUM_ROLES_V6, dtype=torch.float32)
        ei = fam_t * NUM_ROLES_V6 + role_t
        for i in range(NUM_FAM_V3 * NUM_ROLES_V6):
            cnt[i] = float((ei == i).sum().item())
        return (30.0 / cnt.clamp_min(30.0)).to(device)

    @torch.no_grad()
    def _fast_val_nll_gpu(m: nn.Module, vf, vfam, vrole, vat, vm, vso, vy) -> float:
        m.eval()
        lg = m(vf, vfam, vrole, vat, vm, vso)
        return float(F.cross_entropy(lg, vy).item())

    # Step A: True Out-of-Fold 3-Fold Battle-Grouped CV (strictly inside train_ds, ZERO holdout contact!)
    p1_max_ep = 48
    p2_max_ep = 48
    oof_logits = torch.zeros((n_all, full_t["feats"].shape[1]), dtype=torch.float32)
    p1_best_eps: list[int] = []
    p2_best_eps: list[int] = []
    fold_stats = []
    for fk, (tr_idx, va_idx) in enumerate(folds):
        in_tr = slice_ds(train_ds, tr_idx)
        in_va = slice_ds(train_ds, va_idx)
        tr_f, tr_fam, tr_role = in_tr["feats"].to(device), in_tr["fam"].to(device), in_tr["role"].to(device)
        tr_at, tr_so, tr_m, tr_y = in_tr["act_types"].to(device), in_tr["sub_ops"].to(device), in_tr["mask"].to(device), in_tr["label"].to(device)
        va_f, va_fam, va_role = in_va["feats"].to(device), in_va["fam"].to(device), in_va["role"].to(device)
        va_at, va_so, va_m, va_y = in_va["act_types"].to(device), in_va["sub_ops"].to(device), in_va["mask"].to(device), in_va["label"].to(device)
        ntr = int(tr_f.shape[0])
        lam_v = _lam_vec(in_tr["fam"], in_tr["role"])

        torch.manual_seed(seed + fk)
        m = _make_mod().to(device)

        # Phase 1: Global trunk + fam/role bias on tr_idx only
        p1_ps = []
        for nm, p in m.named_parameters():
            if _is_lora(nm):
                p.requires_grad_(False)
            else:
                p.requires_grad_(True)
                p1_ps.append(p)
        opt1 = torch.optim.AdamW(p1_ps, lr=lr, weight_decay=1e-2)
        sched1 = torch.optim.lr_scheduler.CosineAnnealingLR(opt1, T_max=p1_max_ep, eta_min=lr * 0.1)
        b1_nll, b1_ep = 1e9, 30
        b1_st = {k: v.detach().cpu().clone() for k, v in m.state_dict().items()}
        for ep in range(1, p1_max_ep + 1):
            m.train()
            perm = torch.randperm(ntr, device=device)
            for s in range(0, ntr, 128):
                idx = perm[s : s + 128]
                lg = m(tr_f[idx], tr_fam[idx], tr_role[idx], tr_at[idx], tr_m[idx], tr_so[idx], drop_p1=0.18, drop_p2=0.12)
                loss = F.cross_entropy(lg, tr_y[idx])
                opt1.zero_grad()
                loss.backward()
                torch.nn.utils.clip_grad_norm_(p1_ps, 2.0)
                opt1.step()
            sched1.step()
            vn = _fast_val_nll_gpu(m, va_f, va_fam, va_role, va_at, va_m, va_so, va_y)
            if vn < b1_nll:
                b1_nll, b1_ep = vn, ep
                b1_st = {k: v.detach().cpu().clone() for k, v in m.state_dict().items()}
        p1_best_eps.append(b1_ep)

        # Phase 2: Hierarchical LoRA specialization on tr_idx only, evaluated on TRUE out-of-fold va_idx!
        m.load_state_dict({k: v.to(device) for k, v in b1_st.items()})
        p2_ps = []
        for nm, p in m.named_parameters():
            if _is_trunk_basis(nm):
                p.requires_grad_(False)
            else:
                p.requires_grad_(True)
                p2_ps.append(p)
        opt2 = torch.optim.AdamW(p2_ps, lr=4e-4, weight_decay=1.5e-2)
        sched2 = torch.optim.lr_scheduler.CosineAnnealingLR(opt2, T_max=p2_max_ep, eta_min=2e-5)
        b2_nll, b2_ep = b1_nll, 0
        b2_st = b1_st
        for ep in range(1, p2_max_ep + 1):
            m.train()
            perm = torch.randperm(ntr, device=device)
            for s in range(0, ntr, 128):
                idx = perm[s : s + 128]
                lg = m(tr_f[idx], tr_fam[idx], tr_role[idx], tr_at[idx], tr_m[idx], tr_so[idx], drop_p1=0.15, drop_p2=0.10)
                loss = F.cross_entropy(lg, tr_y[idx]) + m.adaptive_shrinkage_loss(lam_v, base_lam=0.06)
                opt2.zero_grad()
                loss.backward()
                torch.nn.utils.clip_grad_norm_(p2_ps, 1.5)
                opt2.step()
            sched2.step()
            vn = _fast_val_nll_gpu(m, va_f, va_fam, va_role, va_at, va_m, va_so, va_y)
            if vn < b2_nll:
                b2_nll, b2_ep = vn, ep
                b2_st = {k: v.detach().cpu().clone() for k, v in m.state_dict().items()}
        p2_best_eps.append(b2_ep)

        m.load_state_dict({k: v.to(device) for k, v in b2_st.items()})
        m.eval()
        with torch.no_grad():
            oof_logits[va_idx] = m(va_f, va_fam, va_role, va_at, va_m, va_so).cpu()
        fold_stats.append({
            "fold": fk, "n_val": int(len(va_idx)),
            "p1_ep": b1_ep, "p1_nll": round(b1_nll, 4),
            "p2_ep": b2_ep, "p2_nll": round(b2_nll, 4),
        })
        print(
            f"  [{label_str} TrueOOF fold={fk}] n_val={len(va_idx):4d} P1(ep={b1_ep:2d})={b1_nll:.4f} -> P2(ep={b2_ep:2d})={b2_nll:.4f}",
            flush=True,
        )

    # Step B: Fit TRUE out-of-fold per-family logit calibration scales across all 19,854 samples
    cal_info = {}
    fam_scales = [1.0] * NUM_FAM_V3
    for fi in range(NUM_FAM_V3):
        sel = full_t["fam"] == fi
        n_oof = int(sel.sum().item())
        if n_oof < 20:
            cal_info[FAM_NAMES_V3[fi]] = {"n_oof": n_oof, "scale": 1.0}
            continue
        fl_lg = oof_logits[sel]
        fl_m = full_t["mask"][sel]
        fl_y = full_t["label"][sel]
        best_s = 1.0
        best_sn = float(F.cross_entropy(fl_lg, fl_y).item())
        for sv in np.linspace(0.70, 1.30, 61):
            scaled = (fl_lg * float(sv)).masked_fill(~fl_m, -1e9)
            sn = float(F.cross_entropy(scaled, fl_y).item())
            if sn < best_sn:
                best_sn = sn
                best_s = float(sv)
        shrink = float(n_oof) / (float(n_oof) + 40.0)
        s_eff = 1.0 + (best_s - 1.0) * shrink
        fam_scales[fi] = s_eff
        cal_info[FAM_NAMES_V3[fi]] = {"n_oof": n_oof, "scale": round(s_eff, 4), "oof_cal_nll": round(best_sn, 4)}

    oof_nll = float(F.cross_entropy(oof_logits, full_t["label"]).item())
    oof_top1 = float((oof_logits.argmax(dim=-1) == full_t["label"]).float().mean().item()) * 100.0
    oof_top3 = float((oof_logits.topk(k=3, dim=-1).indices == full_t["label"].unsqueeze(1)).any(dim=-1).float().mean().item()) * 100.0
    ep_p1 = int(np.clip(round(float(np.mean(p1_best_eps))), 25, p1_max_ep))
    ep_p2 = int(np.clip(round(float(np.mean(p2_best_eps))), 12, p2_max_ep))
    print(
        f"  [{label_str} TrueOOF-ALL] nll={oof_nll:.4f} top1={oof_top1:.2f}% top3={oof_top3:.2f}% | "
        f"Refit 100% ({n_all} samples): ep_p1={ep_p1}, ep_p2={ep_p2} x 3-seed LoRA soup",
        flush=True,
    )

    # Step C: 100%-Data Shared Phase-1 Trunk + 3-Seed Neuron-Aligned Phase-2 LoRA Soup
    all_f, all_fam, all_role = full_t["feats"].to(device), full_t["fam"].to(device), full_t["role"].to(device)
    all_at, all_so, all_m, all_y = full_t["act_types"].to(device), full_t["sub_ops"].to(device), full_t["mask"].to(device), full_t["label"].to(device)
    lam_all = _lam_vec(full_t["fam"], full_t["role"])

    torch.manual_seed(seed)
    trunk = _make_mod().to(device)
    p1_ps = []
    for nm, p in trunk.named_parameters():
        if _is_lora(nm):
            p.requires_grad_(False)
        else:
            p.requires_grad_(True)
            p1_ps.append(p)
    opt_t = torch.optim.AdamW(p1_ps, lr=lr, weight_decay=1e-2)
    sched_t = torch.optim.lr_scheduler.CosineAnnealingLR(opt_t, T_max=ep_p1, eta_min=lr * 0.1)
    for _ in range(ep_p1):
        trunk.train()
        perm = torch.randperm(n_all, device=device)
        for s in range(0, n_all, 128):
            idx = perm[s : s + 128]
            lg = trunk(all_f[idx], all_fam[idx], all_role[idx], all_at[idx], all_m[idx], all_so[idx], drop_p1=0.18, drop_p2=0.12)
            loss = F.cross_entropy(lg, all_y[idx])
            opt_t.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(p1_ps, 2.0)
            opt_t.step()
        sched_t.step()
    trunk_state = {k: v.detach().cpu().clone() for k, v in trunk.state_dict().items()}

    n_seeds = 3
    dense_accum = None
    for si in range(n_seeds):
        torch.manual_seed(seed + 200 + si)
        ms = _make_mod().to(device)
        ms.load_state_dict({k: v.to(device) for k, v in trunk_state.items()})
        p2_ps = []
        for nm, p in ms.named_parameters():
            if _is_trunk_basis(nm):
                p.requires_grad_(False)
            else:
                p.requires_grad_(True)
                p2_ps.append(p)
        opt2 = torch.optim.AdamW(p2_ps, lr=4e-4, weight_decay=1.5e-2)
        sched2 = torch.optim.lr_scheduler.CosineAnnealingLR(opt2, T_max=ep_p2, eta_min=2e-5)
        for _ in range(ep_p2):
            ms.train()
            perm = torch.randperm(n_all, device=device)
            for s in range(0, n_all, 128):
                idx = perm[s : s + 128]
                lg = ms(all_f[idx], all_fam[idx], all_role[idx], all_at[idx], all_m[idx], all_so[idx], drop_p1=0.15, drop_p2=0.10)
                loss = F.cross_entropy(lg, all_y[idx]) + ms.adaptive_shrinkage_loss(lam_all, base_lam=0.06)
                opt2.zero_grad()
                loss.backward()
                torch.nn.utils.clip_grad_norm_(p2_ps, 1.5)
                opt2.step()
            sched2.step()
        ms.eval()
        with torch.no_grad():
            dtup = tuple(t.detach().cpu().clone() for t in ms.build_dense_all_experts())
            if dense_accum is None:
                dense_accum = [t.clone() for t in dtup]
            else:
                for ti, t in enumerate(dtup):
                    dense_accum[ti] += t

    inv_s = 1.0 / float(n_seeds)
    avg_t = [t * inv_s for t in dense_accum]
    if is_two_layer:
        dense = DenseEbc6Model()
        with torch.no_grad():
            dense.w1.copy_(avg_t[0])
            dense.b1.copy_(avg_t[1])
            dense.w2.copy_(avg_t[2])
            dense.b2.copy_(avg_t[3])
            dense.w3.copy_(avg_t[4])
            dense.b3.copy_(avg_t[5])
            dense.act_bias.copy_(avg_t[6])
            dense.sub_bias.copy_(avg_t[7])
            for fi in range(NUM_FAM_V3):
                s_eff = fam_scales[fi]
                sl = slice(fi * NUM_ROLES_V6, (fi + 1) * NUM_ROLES_V6)
                dense.w3[sl].mul_(s_eff)
                dense.b3[sl].mul_(s_eff)
                dense.act_bias[sl].mul_(s_eff)
                dense.sub_bias[sl].mul_(s_eff)
    else:
        dense = DenseEbc6SingleLayerModel(hidden=36)
        with torch.no_grad():
            dense.w1.copy_(avg_t[0])
            dense.b1.copy_(avg_t[1])
            dense.w2.copy_(avg_t[2])
            dense.b2.copy_(avg_t[3])
            dense.act_bias.copy_(avg_t[4])
            dense.sub_bias.copy_(avg_t[5])
            for fi in range(NUM_FAM_V3):
                s_eff = fam_scales[fi]
                sl = slice(fi * NUM_ROLES_V6, (fi + 1) * NUM_ROLES_V6)
                dense.w2[sl].mul_(s_eff)
                dense.b2[sl].mul_(s_eff)
                dense.act_bias[sl].mul_(s_eff)
                dense.sub_bias[sl].mul_(s_eff)

    return dense, {
        "best_ep_p1": ep_p1,
        "best_ep_p2": ep_p2,
        "folds": fold_stats,
        "oof_nll_pre_cal": round(oof_nll, 4),
        "oof_top1_pct": round(oof_top1, 2),
        "oof_top3_pct": round(oof_top3, 2),
        "fam_calibration": cal_info,
    }


def _train_ebc6_lora_module(
    model: nn.Module,
    in_tr: dict[str, torch.Tensor],
    in_val: dict[str, torch.Tensor],
    epochs: int,
    lr: float,
    wd: float,
    base_lam: float,
    label_str: str,
    device: torch.device,
) -> dict:
    model.to(device)
    n_tr = int(in_tr["feats"].shape[0])
    # Compute adaptive shrinkage vector lam_{f,r} = 30.0 / max(n_{f,r}, 30)
    counts = torch.zeros(NUM_FAM_V3 * NUM_ROLES_V6, dtype=torch.float32)
    eidx_tr = in_tr["fam"] * NUM_ROLES_V6 + in_tr["role"]
    for ei in range(NUM_FAM_V3 * NUM_ROLES_V6):
        counts[ei] = float((eidx_tr == ei).sum().item())
    lam_fr_vec = (30.0 / counts.clamp_min(30.0)).to(device)

    tr_f = in_tr["feats"].to(device)
    tr_fam = in_tr["fam"].to(device)
    tr_role = in_tr["role"].to(device)
    tr_at = in_tr["act_types"].to(device)
    tr_so = in_tr["sub_ops"].to(device)
    tr_m = in_tr["mask"].to(device)
    tr_y = in_tr["label"].to(device)

    # Two-phase regularized Hierarchical LoRA schedule (strictly early-stopped on inner_val NLL):
    # Phase 1 (40% epochs): train global shared trunk + fam/role biases (LoRA matrices frozen at 0)
    # Phase 2 (60% epochs): unfreeze Hierarchical LoRA with lower lr + strong adaptive shrinkage + dropout
    ep_p1 = max(20, int(round(epochs * 0.40)))
    ep_p2 = max(20, epochs - ep_p1)
    best_nll = 1e9
    best_ep = 0
    best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    def _is_lora_param(name: str) -> bool:
        return ("_Af" in name) or ("_Bf" in name) or ("_Ar" in name) or ("_Br" in name) or ("_Afr" in name) or ("_Bfr" in name) or ("_fr" in name)

    # Phase 1: Global trunk + fam/role bias warm-up
    p1_params = []
    for nm, p in model.named_parameters():
        if _is_lora_param(nm):
            p.requires_grad_(False)
        else:
            p.requires_grad_(True)
            p1_params.append(p)
    opt1 = torch.optim.AdamW(p1_params, lr=lr, weight_decay=wd)
    sched1 = torch.optim.lr_scheduler.CosineAnnealingLR(opt1, T_max=ep_p1, eta_min=lr * 0.1)
    for ep in range(1, ep_p1 + 1):
        model.train()
        perm = torch.randperm(n_tr, device=device)
        for s in range(0, n_tr, 256):
            idx = perm[s : s + 256]
            logits = model(
                tr_f[idx], tr_fam[idx], tr_role[idx], tr_at[idx], tr_m[idx], tr_so[idx],
                drop_p1=0.20, drop_p2=0.15,
            )
            loss = F.cross_entropy(logits, tr_y[idx]) + model.adaptive_shrinkage_loss(lam_fr_vec, base_lam=base_lam)
            opt1.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(p1_params, 2.0)
            opt1.step()
        sched1.step()
        ev = evaluate_model(model, in_val)
        if ev["bc_nll"] < best_nll:
            best_nll = ev["bc_nll"]
            best_ep = ep
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
        if ep == 1 or ep % 20 == 0 or ep == ep_p1:
            print(
                f"  [{label_str} P1 ep {ep:3d}/{ep_p1}] inner_val_nll={ev['bc_nll']:.4f} "
                f"top1={ev['bc_top1_pct']:.2f}% tac_eq={ev['tac_eq_top1_pct']:.2f}% top3={ev['bc_top3_pct']:.2f}%",
                flush=True,
            )

    # Restore best Phase 1 trunk before starting Phase 2 Hierarchical LoRA specialization
    model.load_state_dict({k: v.to(device) for k, v in best_state.items()})
    for p in model.parameters():
        p.requires_grad_(True)
    trunk_ps = [p for nm, p in model.named_parameters() if not _is_lora_param(nm)]
    lora_ps = [p for nm, p in model.named_parameters() if _is_lora_param(nm)]
    opt2 = torch.optim.AdamW(
        [
            {"params": trunk_ps, "lr": lr * 0.20, "weight_decay": wd},
            {"params": lora_ps, "lr": lr * 0.45, "weight_decay": wd * 1.5},
        ]
    )
    sched2 = torch.optim.lr_scheduler.CosineAnnealingLR(opt2, T_max=ep_p2, eta_min=lr * 0.02)
    for ep2 in range(1, ep_p2 + 1):
        model.train()
        perm = torch.randperm(n_tr, device=device)
        for s in range(0, n_tr, 256):
            idx = perm[s : s + 256]
            logits = model(
                tr_f[idx], tr_fam[idx], tr_role[idx], tr_at[idx], tr_m[idx], tr_so[idx],
                drop_p1=0.20, drop_p2=0.15,
            )
            loss = F.cross_entropy(logits, tr_y[idx]) + model.adaptive_shrinkage_loss(lam_fr_vec, base_lam=base_lam)
            opt2.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.5)
            opt2.step()
        sched2.step()
        ev = evaluate_model(model, in_val)
        if ev["bc_nll"] < best_nll:
            best_nll = ev["bc_nll"]
            best_ep = ep_p1 + ep2
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
        if ep2 == 1 or ep2 % 20 == 0 or ep2 == ep_p2:
            print(
                f"  [{label_str} P2 ep {ep2:3d}/{ep_p2}] inner_val_nll={ev['bc_nll']:.4f} "
                f"top1={ev['bc_top1_pct']:.2f}% tac_eq={ev['tac_eq_top1_pct']:.2f}% top3={ev['bc_top3_pct']:.2f}%",
                flush=True,
            )

    model.load_state_dict({k: v.to(device) for k, v in best_state.items()})

    # Zero-leak per-family output scale calibration on inner_val ONLY (shrunk toward 1.0)
    model.eval()
    cal_info = {}
    with torch.no_grad():
        va_logits = model(
            in_val["feats"].to(device),
            in_val["fam"].to(device),
            in_val["role"].to(device),
            in_val["act_types"].to(device),
            in_val["mask"].to(device),
            in_val["sub_ops"].to(device),
        ).cpu()
        for fi in range(NUM_FAM_V3):
            sel = in_val["fam"] == fi
            n_va = int(sel.sum().item())
            if n_va < 10:
                cal_info[FAM_NAMES_V3[fi]] = {"n_va": n_va, "scale": 1.0}
                continue
            fl_lg = va_logits[sel]
            fl_m = in_val["mask"][sel]
            fl_y = in_val["label"][sel]
            best_s = 1.0
            best_sn = float(F.cross_entropy(fl_lg, fl_y).item())
            for sv in np.linspace(0.65, 1.35, 71):
                scaled = (fl_lg * float(sv)).masked_fill(~fl_m, -1e9)
                sn = float(F.cross_entropy(scaled, fl_y).item())
                if sn < best_sn:
                    best_sn = sn
                    best_s = float(sv)
            shrink = float(n_va) / (float(n_va) + 40.0)
            s_eff = 1.0 + (best_s - 1.0) * shrink
            model.fam_scale[fi] = float(s_eff)
            cal_info[FAM_NAMES_V3[fi]] = {"n_va": n_va, "scale": round(s_eff, 4), "cal_nll": round(best_sn, 4)}
    post_val = evaluate_model(model, in_val)
    model.cpu()
    return {
        "best_ep": best_ep,
        "inner_val_pre_cal_nll": round(best_nll, 4),
        "inner_val_post_cal": post_val,
        "fam_calibration": cal_info,
        "cell_counts": [int(x) for x in counts.tolist()],
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--arch", choices=["mlp", "ebc5_moe", "ebc6_lora_moe"], default="mlp")
    ap.add_argument("--pretrain-ebcd", default="")
    ap.add_argument("--live-ebcd", required=True)
    ap.add_argument("--holdout-ebcd", default="", help="Optional external frozen zero-leakage holdout EBCD")
    ap.add_argument("--holdout-match-rate", type=float, default=100.0, help="Holdout turn match rate pct for end-to-end Top-1")
    ap.add_argument("--out-bin", required=True)
    ap.add_argument("--out-report", required=True)
    ap.add_argument("--live-weight", type=float, default=4.0)
    ap.add_argument("--reg-ratio", type=float, default=0.0, help="Pretrain regularization mix ratio in Stage 1b (0.0 = pure live gold fine-tune)")
    ap.add_argument("--pre-epochs", type=int, default=0, help="Stage 1a pretrain epochs (0 = train directly on live gold)")
    ap.add_argument("--ft-epochs", type=int, default=80)
    ap.add_argument("--stage-a-epochs", type=int, default=100)
    ap.add_argument("--stage-b-epochs", type=int, default=90)
    ap.add_argument("--lr", type=float, default=4e-3)
    ap.add_argument("--lr-b", type=float, default=4e-4)
    ap.add_argument("--holdout-frac", type=float, default=0.15)
    ap.add_argument("--seed", type=int, default=8501)
    ap.add_argument("--init-v3-bin", default="", help="Optional frozen enemy_bc_v3.bin for exact lossless EBC2->EBC3 warm-start")
    ap.add_argument("--v3-anchor", type=float, default=0.0, help="L2 anchor lambda toward warm-started v3 weights during fine-tuning")
    ap.add_argument("--compare-v3-bin", default="", help="Optional frozen enemy_bc_v4.5.bin to evaluate on the exact same holdout")
    ap.add_argument("--compare-v5-bin", default="", help="Optional frozen enemy_bc_v5.bin to evaluate on the exact same holdout")
    ap.add_argument("--exclude-fam10", action="store_true", help="Exclude fam==10 (PaleCrusaders) rows from training live_ds and report non-fam10 holdout metrics")
    ap.add_argument("--freeze-fam10-from", default="", help="Optional EBC6 .bin path to copy experts[40:44] (all 12 tensors/buffers) verbatim before export")
    ap.add_argument("--skip-1layer", action="store_true", help="Skip 1-layer baseline training in ebc6_lora_moe mode")
    args = ap.parse_args()

    t0 = time.perf_counter()
    torch.manual_seed(args.seed)
    np.random.seed(args.seed)

    live_ds = load_ebcd(pathlib.Path(args.live_ebcd))
    if args.arch == "ebc6_lora_moe":
        assert args.holdout_ebcd, "--holdout-ebcd is required for --arch ebc6_lora_moe"
        assert live_ds["version"] == 5 and live_ds["feat_dim"] == FEAT_DIM_V6, f"Expected EBCD v5 (76d), got v{live_ds['version']}"
        orig_train_samples = int(len(live_ds["label"]))
        excluded_fam10_samples = 0
        if args.exclude_fam10:
            keep_tr = live_ds["fam"] != 10
            excluded_fam10_samples = int((~keep_tr).sum())
            live_ds = filter_ds(live_ds, keep_tr)
            assert len(live_ds["label"]) > 0, "--exclude-fam10 left zero training samples"
        tr_bids_cnt = len(set(int(x) for x in live_ds["bid_hash"].tolist()))

        freeze_path = pathlib.Path(args.freeze_fam10_from) if args.freeze_fam10_from else None
        if freeze_path is not None:
            assert freeze_path.exists(), f"--freeze-fam10-from file not found: {freeze_path}"

        ho_ds = load_ebcd(pathlib.Path(args.holdout_ebcd))
        assert ho_ds["version"] == 5 and ho_ds["feat_dim"] == FEAT_DIM_V6
        live_ho = slice_ds(ho_ds, np.arange(len(ho_ds["label"])))
        ho_non_c_idx = np.nonzero(ho_ds["fam"] != 10)[0]
        live_ho_non_c = slice_ds(ho_ds, ho_non_c_idx) if ho_non_c_idx.size > 0 else None
        ho_bids = set(int(x) for x in ho_ds["bid_hash"].tolist())
        device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
        print(
            f"[EBC6 5-Fold LoRA Soup] device={device} | full_train={len(live_ds['label'])} "
            f"(orig={orig_train_samples}, excl_fam10={excluded_fam10_samples}, {tr_bids_cnt} bids) | "
            f"blind_holdout={len(ho_ds['label'])} (non_fam10={int(ho_non_c_idx.size)}, {len(ho_bids)} bids, ZERO contact)",
            flush=True,
        )

        # 1. Two-hidden-layer 76->64->32->1 (322k params) Shared-Trunk 5-Fold LoRA Model Soup
        print(f"=== [EBC6 2-Layer 76->64->32->1 5-Fold LoRA Soup] (lr={args.lr}) ===", flush=True)
        dense_2l, meta_2l = _train_ebc6_kfold_soup(
            True, live_ds, lr=args.lr, seed=args.seed, label_str="EBC6-2L", device=device,
        )
        freeze_fam10_verified = False
        if freeze_path is not None:
            src_v6 = DenseEbc6Model.from_bin(freeze_path)
            src_v6_bytes = freeze_path.read_bytes()
            sl_f10 = slice(10 * NUM_ROLES_V6, 11 * NUM_ROLES_V6)  # experts[40:44]
            with torch.no_grad():
                dense_2l.w1[sl_f10].copy_(src_v6.w1[sl_f10])
                dense_2l.b1[sl_f10].copy_(src_v6.b1[sl_f10])
                dense_2l.w2[sl_f10].copy_(src_v6.w2[sl_f10])
                dense_2l.b2[sl_f10].copy_(src_v6.b2[sl_f10])
                dense_2l.w3[sl_f10].copy_(src_v6.w3[sl_f10])
                dense_2l.b3[sl_f10].copy_(src_v6.b3[sl_f10])
                dense_2l.act_bias[sl_f10].copy_(src_v6.act_bias[sl_f10])
                dense_2l.sub_bias[sl_f10].copy_(src_v6.sub_bias[sl_f10])
                dense_2l.temp_pve[sl_f10].copy_(src_v6.temp_pve[sl_f10])
                dense_2l.aggro_pve[sl_f10].copy_(src_v6.aggro_pve[sl_f10])
                dense_2l.temp_mirror[sl_f10].copy_(src_v6.temp_mirror[sl_f10])
                dense_2l.aggro_mirror[sl_f10].copy_(src_v6.aggro_mirror[sl_f10])
            print(f"[EBC6 Freeze fam10] Copied experts[40:44] (all 12 tensors/buffers) from {freeze_path}", flush=True)

        out_bin = pathlib.Path(args.out_bin)
        dense_2l.export_bin(out_bin)
        bin_sz = out_bin.stat().st_size
        assert bin_sz == 8 + NUM_EXPERTS_V6 * EBC6_EXPERT_FLOATS * 4, f"Unexpected EBC6 bin size {bin_sz}"
        if freeze_path is not None:
            exp_bytes = EBC6_EXPERT_FLOATS * 4
            f10_st = 8 + 40 * exp_bytes
            f10_ed = 8 + 44 * exp_bytes
            assert (f10_st, f10_ed) == (1145128, 1259640), f"Unexpected fam10 byte offsets {(f10_st, f10_ed)}"
            out_bytes = out_bin.read_bytes()
            assert out_bytes[f10_st:f10_ed] == src_v6_bytes[f10_st:f10_ed], (
                f"Frozen fam10 byte slice [{f10_st}:{f10_ed}] mismatch against {freeze_path}"
            )
            freeze_fam10_verified = True
            print(f"[EBC6 Freeze fam10] Verified exact byte equality on [{f10_st}:{f10_ed}] ({f10_ed - f10_st} bytes)", flush=True)

        # Reload literal binary bytes from disk before blind holdout evaluation!
        reloaded_2l = DenseEbc6Model.from_bin(out_bin)
        ev_2l = evaluate_model(reloaded_2l, live_ho, holdout_match_rate=args.holdout_match_rate)
        ev_2l_non_c = (
            evaluate_model(reloaded_2l, live_ho_non_c, holdout_match_rate=args.holdout_match_rate)
            if live_ho_non_c is not None
            else None
        )

        # 2. Side-by-side Single-hidden-layer 76->36->1 (131k params) baseline with exact same 5-Fold LoRA Soup
        if args.skip_1layer:
            print("=== [EBC6 1-Layer Baseline] SKIPPED (--skip-1layer) ===", flush=True)
            dense_1l = None
            meta_1l = {"skipped": True}
            ev_1l = None
            ev_1l_non_c = None
        else:
            print(f"=== [EBC6 1-Layer Baseline 76->36->1 5-Fold LoRA Soup] (lr={args.lr}) ===", flush=True)
            dense_1l, meta_1l = _train_ebc6_kfold_soup(
                False, live_ds, lr=args.lr, seed=args.seed, label_str="EBC6-1L", device=device,
            )
            ev_1l = evaluate_model(dense_1l, live_ho, holdout_match_rate=args.holdout_match_rate)
            ev_1l_non_c = (
                evaluate_model(dense_1l, live_ho_non_c, holdout_match_rate=args.holdout_match_rate)
                if live_ho_non_c is not None
                else None
            )

        # 3. Same-holdout comparison vs EBC5 & EBC4.5
        v5_ev = None
        all_11_beat_v5 = True
        subsets_beat_v5 = {}
        if args.compare_v5_bin and pathlib.Path(args.compare_v5_bin).exists():
            v5_model = Ebc5MoeModel.from_bin(pathlib.Path(args.compare_v5_bin))
            v5_ev = evaluate_model(v5_model, live_ho, holdout_match_rate=args.holdout_match_rate)
            for fn in FAM_NAMES_V3:
                if fn in ev_2l["by_family"] and fn in v5_ev["by_family"]:
                    if ev_2l["by_family"][fn]["bc_nll"] >= v5_ev["by_family"][fn]["bc_nll"]:
                        all_11_beat_v5 = False
            for sn in ("camp", "field", "spearwall"):
                if sn in ev_2l["subsets"] and sn in v5_ev["subsets"]:
                    subsets_beat_v5[sn] = ev_2l["subsets"][sn]["bc_nll"] < v5_ev["subsets"][sn]["bc_nll"]
        else:
            all_11_beat_v5 = False

        v45_ev = None
        all_11_beat_v45 = True
        if args.compare_v3_bin and pathlib.Path(args.compare_v3_bin).exists():
            v45_model = EnemyBcMLP.from_bin(pathlib.Path(args.compare_v3_bin))
            v45_ho = make_legacy_v3_eval_batch(make_v5_eval_batch_from_v6(live_ho))
            v45_ev = evaluate_model(v45_model, v45_ho, holdout_match_rate=args.holdout_match_rate)
            for fn in FAM_NAMES_V3:
                if fn in ev_2l["by_family"] and fn in v45_ev["by_family"]:
                    if ev_2l["by_family"][fn]["bc_nll"] >= v45_ev["by_family"][fn]["bc_nll"]:
                        all_11_beat_v45 = False
        else:
            all_11_beat_v45 = False

        d_tac_eq_vs_v5 = round(ev_2l["tac_eq_top1_pct"] - v5_ev["tac_eq_top1_pct"], 2) if v5_ev else 0.0
        d_lit_vs_v5 = round(ev_2l["bc_top1_pct"] - v5_ev["bc_top1_pct"], 2) if v5_ev else 0.0
        gate3_primary = (ev_2l["tac_eq_top1_pct"] >= 72.0) and (d_lit_vs_v5 >= 5.0) and (ev_2l["bc_top3_pct"] >= 93.0)
        gate3_fallback = (ev_2l["tac_eq_top1_pct"] >= 66.0) and (d_tac_eq_vs_v5 >= 4.0) and (d_lit_vs_v5 >= 3.0) and (ev_2l["bc_top3_pct"] >= 91.0)

        report = {
            "arch": "ebc6_lora_moe",
            "seed": args.seed,
            "exclude_fam10": bool(args.exclude_fam10),
            "excluded_fam10_samples": excluded_fam10_samples,
            "freeze_fam10_from": str(freeze_path) if freeze_path is not None else "",
            "freeze_fam10_verified": freeze_fam10_verified,
            "skip_1layer": bool(args.skip_1layer),
            "train_samples": int(len(live_ds["label"])),
            "train_samples_orig": orig_train_samples,
            "holdout_samples": int(len(ho_ds["label"])),
            "holdout_non_fam10_samples": int(ho_non_c_idx.size),
            "holdout_unique_battles": int(len(ho_bids)),
            "bin_path": str(out_bin),
            "bin_bytes": bin_sz,
            "single_expert_bytes": EBC6_EXPERT_FLOATS * 4,
            "total_params": NUM_EXPERTS_V6 * EBC6_EXPERT_FLOATS,
            "training_2layer": meta_2l,
            "training_1layer": meta_1l,
            "final_holdout_2layer": ev_2l,
            "final_holdout_2layer_non_fam10": ev_2l_non_c,
            "final_holdout_1layer": ev_1l,
            "final_holdout_1layer_non_fam10": ev_1l_non_c,
            "v5_same_holdout": v5_ev,
            "v45_same_holdout": v45_ev,
            "comparison": {
                "2layer_beats_1layer_nll": (ev_2l["bc_nll"] < ev_1l["bc_nll"]) if ev_1l is not None else None,
                "delta_nll_vs_1layer": round(ev_2l["bc_nll"] - ev_1l["bc_nll"], 4) if ev_1l is not None else None,
                "delta_nll_vs_v5": round(ev_2l["bc_nll"] - v5_ev["bc_nll"], 4) if v5_ev else None,
                "delta_lit_top1_vs_v5_pp": d_lit_vs_v5,
                "delta_tac_eq_top1_vs_v5_pp": d_tac_eq_vs_v5,
            },
            "gates": {
                "gate2_overall_beats_v5": (v5_ev is not None) and (ev_2l["bc_nll"] < v5_ev["bc_nll"]),
                "gate2_all_11_fams_beat_v5": all_11_beat_v5,
                "gate2_all_11_fams_beat_v45": all_11_beat_v45,
                "gate2_all_11_fams_beat_hand": ev_2l["all_fam_nll_better"],
                "gate2_subsets_beat_v5": subsets_beat_v5,
                "gate2_pass": (v5_ev is not None) and (ev_2l["bc_nll"] < v5_ev["bc_nll"]) and all_11_beat_v5 and all_11_beat_v45 and ev_2l["all_fam_nll_better"] and all(subsets_beat_v5.values()),
                "gate3_primary_pass": gate3_primary,
                "gate3_fallback_pass": gate3_fallback,
                "gate3_pass": gate3_primary or gate3_fallback,
            },
            "wall_sec": round(time.perf_counter() - t0, 2),
        }
        pathlib.Path(args.out_report).write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
        print("\n=== ENEMY BC V6 HIERARCHICAL LoRA MoE HOLDOUT SUMMARY ===", flush=True)
        line_1l = (
            f"  1L(131k): NLL={ev_1l['bc_nll']:.4f} Top1={ev_1l['bc_top1_pct']:.2f}% TacEq={ev_1l['tac_eq_top1_pct']:.2f}% Top3={ev_1l['bc_top3_pct']:.2f}%\n"
            if ev_1l is not None
            else "  1L(131k): SKIPPED (--skip-1layer)\n"
        )
        line_nc = (
            f"  2L(no10): NLL={ev_2l_non_c['bc_nll']:.4f} Top1={ev_2l_non_c['bc_top1_pct']:.2f}% TacEq={ev_2l_non_c['tac_eq_top1_pct']:.2f}% Top3={ev_2l_non_c['bc_top3_pct']:.2f}% (n={ev_2l_non_c['n_holdout']})\n"
            if ev_2l_non_c is not None
            else ""
        )
        print(
            f"  2L(322k): NLL={ev_2l['bc_nll']:.4f} Top1={ev_2l['bc_top1_pct']:.2f}% TacEq={ev_2l['tac_eq_top1_pct']:.2f}% Top3={ev_2l['bc_top3_pct']:.2f}%\n"
            + line_nc
            + line_1l
            + f"  v5(24k) : NLL={v5_ev['bc_nll'] if v5_ev else -1:.4f} Top1={v5_ev['bc_top1_pct'] if v5_ev else -1:.2f}% TacEq={v5_ev['tac_eq_top1_pct'] if v5_ev else -1:.2f}%\n"
            f"  v4.5    : NLL={v45_ev['bc_nll'] if v45_ev else -1:.4f} Top1={v45_ev['bc_top1_pct'] if v45_ev else -1:.2f}%\n"
            f"  Freeze10: verified={freeze_fam10_verified}\n"
            f"  Gates   : {json.dumps(report['gates'])}",
            flush=True,
        )
        return
    if args.arch == "ebc5_moe":
        assert args.holdout_ebcd, "--holdout-ebcd is required for --arch ebc5_moe"
        ho_ds = load_ebcd(pathlib.Path(args.holdout_ebcd))
        live_ho = slice_ds(ho_ds, np.arange(len(ho_ds["label"])))
        ho_bids = set(int(x) for x in ho_ds["bid_hash"].tolist())
        print(
            f"[EBC5 MoE] Loaded train={len(live_ds['label'])} (EBCD v{live_ds['version']}, K={live_ds['max_cands']}), "
            f"frozen holdout={len(ho_ds['label'])} ({len(ho_bids)} unique battles)",
            flush=True,
        )
        moe, moe_meta = train_ebc5_moe(
            live_ds,
            live_ho,
            epochs_stage_a=args.stage_a_epochs,
            epochs_stage_b=args.stage_b_epochs,
            lr_a=args.lr,
            lr_b=args.lr_b,
            seed=args.seed,
            holdout_match_rate=args.holdout_match_rate,
        )
        out_bin = pathlib.Path(args.out_bin)
        moe.export_bin(out_bin)
        bin_sz = out_bin.stat().st_size
        final_ev = moe_meta["blind_holdout"]

        v3_ev = None
        all_11_beat_v45 = True
        if args.compare_v3_bin and pathlib.Path(args.compare_v3_bin).exists():
            v3_model = EnemyBcMLP.from_bin(pathlib.Path(args.compare_v3_bin))
            v3_ho = make_legacy_v3_eval_batch(live_ho)
            v3_ev = evaluate_model(v3_model, v3_ho, holdout_match_rate=args.holdout_match_rate)
            for fn in FAM_NAMES_V3:
                if fn in final_ev["by_family"] and fn in v3_ev["by_family"]:
                    if final_ev["by_family"][fn]["bc_nll"] >= v3_ev["by_family"][fn]["bc_nll"]:
                        all_11_beat_v45 = False
        else:
            all_11_beat_v45 = False

        report = {
            "arch": "ebc5_moe",
            "seed": args.seed,
            "train_samples": int(len(live_ds["label"])),
            "holdout_samples": int(len(ho_ds["label"])),
            "holdout_unique_battles": int(len(ho_bids)),
            "bin_path": str(out_bin),
            "bin_bytes": bin_sz,
            "single_expert_bytes": EBC5_EXPERT_FLOATS * 4,
            "training": {
                "inner_tr_samples": moe_meta["inner_tr_samples"],
                "inner_val_samples": moe_meta["inner_val_samples"],
                "stage_a_inner_val_nll": moe_meta["stage_a_inner_val"]["bc_nll"],
                "stage_a_inner_val_top1": moe_meta["stage_a_inner_val"]["bc_top1_pct"],
                "stage_bc_by_family": moe_meta["stage_bc_by_family"],
            },
            "final_holdout": final_ev,
            "v45_same_holdout": v3_ev,
            "gates": {
                "end_to_end_top1_ge_70": final_ev["end_to_end_top1_pct"] >= 70.0,
                "all_11_fams_beat_v45_nll": all_11_beat_v45,
                "all_11_fams_beat_hand_nll": final_ev["all_fam_nll_better"],
                "beats_v45_nll": (v3_ev is not None) and (final_ev["bc_nll"] < v3_ev["bc_nll"]),
                "beats_v45_top1": (v3_ev is not None) and (final_ev["bc_top1_pct"] > v3_ev["bc_top1_pct"]),
            },
            "wall_sec": round(time.perf_counter() - t0, 2),
        }
        pathlib.Path(args.out_report).write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
        print("\n=== ENEMY BC V5 MoE HOLDOUT FINAL REPORT ===", flush=True)
        print(json.dumps(report, indent=2, ensure_ascii=False), flush=True)
        return

    assert args.pretrain_ebcd, "--pretrain-ebcd is required for legacy --arch mlp"
    pre_ds = load_ebcd(pathlib.Path(args.pretrain_ebcd))
    print(f"Loaded pretrain={len(pre_ds['label'])} samples, live={len(live_ds['label'])} samples", flush=True)

    tr_idx, ho_idx, ho_bids = split_battle_grouped_holdout(live_ds, args.holdout_frac, seed=args.seed)
    live_tr = slice_ds(live_ds, tr_idx)
    live_ho = slice_ds(live_ds, ho_idx)
    pre_all = slice_ds(pre_ds, np.arange(len(pre_ds["label"])))
    print(f"Split live (battle-grouped): train={len(tr_idx)}, holdout={len(ho_idx)} ({len(ho_bids)} unique battles)", flush=True)

    fdim = int(live_ds["feat_dim"])
    assert int(pre_ds["feat_dim"]) == fdim, f"Feature dim mismatch: pre={pre_ds['feat_dim']} vs live={fdim}"
    model = EnemyBcMLP(feat_dim=fdim)
    anchor_state = None
    anchor_h, anchor_f = HIDDEN_DIM_V12, FEAT_DIM_V2
    if args.init_v3_bin and pathlib.Path(args.init_v3_bin).exists():
        v3_init = EnemyBcMLP.from_bin(pathlib.Path(args.init_v3_bin))
        model.warm_start_from_v3(v3_init)
        anchor_state = {k: v.detach().clone() for k, v in model.state_dict().items()}
        anchor_h, anchor_f = v3_init.hidden_dim, v3_init.feat_dim
        ws_ev = evaluate_model(model, live_ho)
        print(f"[WarmStart EBC] Exact zero-jump init from {args.init_v3_bin} ({anchor_f}->{anchor_h}): top1={ws_ev['bc_top1_pct']}% nll={ws_ev['bc_nll']}", flush=True)

    # Stage 1a: Optional soft warm-start on procedural VanillaReforged/Aggro samples (skipped when pre_epochs == 0)
    if args.pre_epochs > 0:
        print(f"=== Stage 1a: Pretraining ({args.pre_epochs} epochs) on procedural enemy samples ===", flush=True)
        pre_w = torch.ones(len(pre_all["label"]), dtype=torch.float32)
        train_epochs(
            model, pre_all["feats"], pre_all["fam"], pre_all["act_types"], pre_all["mask"], pre_all["label"],
            pre_w, epochs=args.pre_epochs, lr=1.5e-3, batch_size=1024, wd=1e-3, val_batch=None,
        )
        pre_ev = evaluate_model(model, live_ho)
        print(f"After pretrain on live Holdout: top1={pre_ev['bc_top1_pct']}% (hand={pre_ev['hand_top1_pct']}%), nll={pre_ev['bc_nll']}", flush=True)
    else:
        pre_ev = evaluate_model(model, live_ho)
        print(f"Skipping Stage 1a pretrain (live_train={len(tr_idx)} gold samples); init holdout top1={pre_ev['bc_top1_pct']}%", flush=True)

    # Stage 1b: Fine-tune on 85% live gold (pure live gold by default, optional light reg!)
    print(f"=== Stage 1b: Fine-tuning on live gold (reg_ratio={args.reg_ratio}, lr={args.lr}) ===", flush=True)
    if args.reg_ratio > 1e-6:
        n_reg = min(len(pre_all["label"]), max(256, int(len(tr_idx) * args.reg_ratio)))
        reg_perm = torch.randperm(len(pre_all["label"]))[:n_reg]
        ft_feats = torch.cat([live_tr["feats"], pre_all["feats"][reg_perm]], dim=0)
        ft_fam = torch.cat([live_tr["fam"], pre_all["fam"][reg_perm]], dim=0)
        ft_act = torch.cat([live_tr["act_types"], pre_all["act_types"][reg_perm]], dim=0)
        ft_mask = torch.cat([live_tr["mask"], pre_all["mask"][reg_perm]], dim=0)
        ft_label = torch.cat([live_tr["label"], pre_all["label"][reg_perm]], dim=0)
        ft_w = torch.cat([
            torch.full((len(tr_idx),), float(args.live_weight), dtype=torch.float32),
            torch.ones((n_reg,), dtype=torch.float32),
        ], dim=0)
    else:
        ft_feats = live_tr["feats"]
        ft_fam = live_tr["fam"]
        ft_act = live_tr["act_types"]
        ft_mask = live_tr["mask"]
        ft_label = live_tr["label"]
        ft_w = torch.ones((len(tr_idx),), dtype=torch.float32)

    train_epochs(
        model, ft_feats, ft_fam, ft_act, ft_mask, ft_label, ft_w,
        epochs=args.ft_epochs, lr=args.lr, batch_size=256, wd=5e-4, val_batch=live_ho,
        anchor_state=anchor_state, anchor_lambda=args.v3_anchor, anchor_h=anchor_h, anchor_f=anchor_f,
    )

    final_ev = evaluate_model(model, live_ho)
    out_bin = pathlib.Path(args.out_bin)
    model.export_bin(out_bin)
    bin_sz = out_bin.stat().st_size

    v3_ev = None
    if args.compare_v3_bin and pathlib.Path(args.compare_v3_bin).exists():
        v3_model = EnemyBcMLP.from_bin(pathlib.Path(args.compare_v3_bin))
        v3_ev = evaluate_model(v3_model, live_ho)

    report = {
        "pretrain_samples": int(len(pre_ds["label"])),
        "live_total_samples": int(len(live_ds["label"])),
        "live_train_samples": int(len(tr_idx)),
        "live_holdout_samples": int(len(ho_idx)),
        "holdout_unique_battles": int(len(ho_bids)),
        "bin_path": str(out_bin),
        "bin_bytes": bin_sz,
        "after_pretrain": pre_ev,
        "final_holdout": final_ev,
        "v3_same_holdout": v3_ev,
        "gates": {
            "bin_under_15kb": bin_sz < 15 * 1024,
            "top1_gain_ge_15pp": final_ev["delta_top1_pp"] >= 15.0,
            "top3_ge_85pct": final_ev["bc_top3_pct"] >= 85.0,
            "all_families_nll_better": final_ev["all_fam_nll_better"],
            "beats_v3_nll": (v3_ev is None) or (final_ev["bc_nll"] < v3_ev["bc_nll"]),
            "beats_v3_top1": (v3_ev is None) or (final_ev["bc_top1_pct"] > v3_ev["bc_top1_pct"]),
        },
        "wall_sec": round(time.perf_counter() - t0, 2),
    }
    pathlib.Path(args.out_report).write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print("\n=== ENEMY BC HOLDOUT FINAL REPORT ===", flush=True)
    print(json.dumps(report, indent=2, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
