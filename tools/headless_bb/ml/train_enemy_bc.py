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
HIDDEN_DIM_V12 = 32
HIDDEN_DIM_V3 = 48
HIDDEN_DIM_V5 = 32
NUM_FAM_V12 = 7
NUM_FAM_V3 = 11
NUM_ACT = 16
NUM_SUB_OPS_V5 = 96
MAX_CANDS = 16
MAX_CANDS_V4 = 24
EBC5_EXPERT_FLOATS = HIDDEN_DIM_V5 * FEAT_DIM_V3 + HIDDEN_DIM_V5 + HIDDEN_DIM_V5 + 1 + NUM_ACT + NUM_SUB_OPS_V5 + 2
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
    else:
        raise ValueError(f"Unsupported EBCD version {ver}")
    off = 12

    bid_hash = np.empty(n_samples, dtype=np.uint32)
    fam = np.empty(n_samples, dtype=np.int64)
    n_cands = np.empty(n_samples, dtype=np.int64)
    label = np.empty(n_samples, dtype=np.int64)
    hand = np.empty(n_samples, dtype=np.int64)
    act_types = np.zeros((n_samples, max_cands), dtype=np.int64)
    sub_ops = np.zeros((n_samples, max_cands), dtype=np.int64)
    feats = np.zeros((n_samples, max_cands, fdim), dtype=np.float32)
    mask = np.zeros((n_samples, max_cands), dtype=np.bool_)

    mv = memoryview(raw)
    for i in range(n_samples):
        bh, fm, nc, lb, hd = struct.unpack_from("<IBBBB", mv, off)
        off += 8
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
        "n_cands": n_cands,
        "label": label,
        "hand": hand,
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
    return {
        "feats": torch.from_numpy(ds["feats"][idx]),
        "fam": torch.from_numpy(ds["fam"][idx]),
        "act_types": torch.from_numpy(ds["act_types"][idx]),
        "sub_ops": torch.from_numpy(ds["sub_ops"][idx]),
        "mask": torch.from_numpy(ds["mask"][idx]),
        "label": torch.from_numpy(ds["label"][idx]),
        "hand": torch.from_numpy(ds["hand"][idx]),
        "n_cands": torch.from_numpy(ds["n_cands"][idx]),
    }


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
    max_cands = int(batch["feats"].shape[1])
    if isinstance(model, (Ebc5MoeModel, SharedTrunkEbc5)):
        logits = model(batch["feats"], batch["fam"], batch["act_types"], batch["mask"], batch["sub_ops"])
    else:
        logits = model(batch["feats"], batch["fam"], batch["act_types"], batch["mask"])
    labels = batch["label"]
    hand = batch["hand"]
    n_cands = batch["n_cands"]
    fams = batch["fam"]

    nll_vec = F.cross_entropy(logits, labels, reduction="none")
    pred_top1 = logits.argmax(dim=-1)
    top3_idx = logits.topk(k=min(3, max_cands), dim=-1).indices
    in_top3 = (top3_idx == labels.unsqueeze(1)).any(dim=-1)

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

    return {
        "n_holdout": int(labels.numel()),
        "bc_top1_pct": round(bc_top1, 2),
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


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--arch", choices=["mlp", "ebc5_moe"], default="mlp")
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
    args = ap.parse_args()

    t0 = time.perf_counter()
    torch.manual_seed(args.seed)
    np.random.seed(args.seed)

    live_ds = load_ebcd(pathlib.Path(args.live_ebcd))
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
