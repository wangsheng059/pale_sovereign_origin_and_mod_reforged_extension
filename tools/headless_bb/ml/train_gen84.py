#!/usr/bin/env python3
"""Gen 84 Stage 3: Two-Round Expert Iteration (EI-1 + EI-2, 1.5M-2.0M `.zbin v5` nodes),
Exact-Python K<=32 Hard-Case Calibration, and Dual-Head Antisymmetric ~9.4M `HexAfterstateNetGen79` Training.

Strict Single-GPU-Process Isolation (NEVER initializes PyTorch CUDA and ORT/TRT concurrently):
  - `--gen-only`: Generates unbiased `val_crn64_g84.zbin` (pure 64-CRN real terminal) + `.zbin v5` (`F_ENT=54`,
    `K<=32`, `eco_mode=5`, Pure Plan B trajectories + `U_pve` / `Q_sym` / `pve_aux[5]` / `z_outcome` dual-head labels).
    Uses ONLY Rust 24-core + optional ORT TRT FP16 teacher (`ZERO` PyTorch import!).
  - `--gen-exact-py-only`: 100% CPU multiprocessing (`ZERO` GPU) Exact-Python CRN `K<=32` calibration across
    all 6 origins with 2.0x Orcs/Undead oversampling, Rounds 2-7 clash & Rounds 18-32 endgame focus.
  - `--train-only`: 100% pure PyTorch CUDA BF16 (`ZERO` ORT/TRT initialization). Trains `build_gen84_afterstate_10m`
    (`d_model=320, n_heads=8, n_layers=6, d_ff=1280, f_ent=54, aux_dim=6, dim_in=1040`), warm-started from
    `gen83_afterstate_9m.pt` (for EI-1, unfrozen full backbone!) or `gen84_ei1_10m.pt` (for EI-2), with
    streaming shard prefetch, `(n_ent, k)` microbatch bucketing, 1B-vs-2B symmetry anchoring on both `v_anti`
    and 3-way `(P_win, P_timeout, P_loss)`, optional polish, and ONNX + `G79I` head export.
  - `--dump-pt-ref`: Pure PyTorch CUDA pass dumping reference outputs on `val_crn64_g84.zbin` for TRT parity check.
  - `--verify-onnx-only`: Pure Rust ORT TRT FP16 pass verifying ALL Stage 3 model gates:
      * RTX 4090 TRT FP16 `N=64, B=64 P50 <= 4.5 ms` and `N=64, B=128 P50 <= 8.8 ms`,
      * 5-eco GPU `v_anti` antisymmetry == `0.00e+00`, 3-way `|P_win(swap) - P_loss| < 1e-4`,
      * PyTorch vs TRT FP16 `max_val_err <= 0.004`.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import copy
import gc
import hashlib
import json
import math
import os
import pathlib
import pickle
import queue
import sys
import threading
import time
import zlib
from collections import Counter
from typing import Dict, List, Optional, Tuple

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
DEFAULT_EI1_DIR = DATA_DIR / "_tmp_g84_ei1_shards"
DEFAULT_EI2_DIR = DATA_DIR / "_tmp_g84_ei2_shards"
DEFAULT_VAL_DIR = DATA_DIR / "_tmp_g84_val"
EXACT_PY_G84_PATH = DEFAULT_VAL_DIR / "exact_py_k32_gen84.pkl.zlib"

VALUE_SCALE = 175.0
SOFTMAX_TAU = 13.0
PAIR_MIN_DQ = 6.0
PAIR_MIN_SNR_Z = 0.75
SE_FLOOR = 4.0
CONTESTED_Q_MAX = 245.0
EARLY_ROUND_GLOB_MAX = 7.5 / 15.0  # R1-R7 clash focus
LATE_ROUND_GLOB_MIN = 17.5 / 15.0  # R18-R32 endgame focus

_WORKER_SNAPS: Dict[str, dict] = {}
_WORKER_G75: Dict[str, float] = {}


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
    # Explicitly double-guard Dev-96, Dev-48, Blind300 Gen83, and Blind300 Gen84 with local canonical hash too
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


def _is_orc_or_undead_snap(key: str, s: dict) -> bool:
    fam = str(s.get("enemy_family", "")).lower()
    if fam in ("orcs", "undead"):
        return True
    kl = key.lower()
    return any(tok in kl for tok in ("orc", "undead", "necro", "ancient", "zombie", "legion", "berserk", "warlord"))


def load_gen84_real_train_pool(
    telemetry_clean_json: Optional[pathlib.Path] = None,
) -> Tuple[List[str], Dict[str, int]]:
    """Load strictly zero-leakage Gen 84 real training pool (6 origins balanced + 2.0x Orcs/Undead + Mirror + Telemetry).

    Enforces ZERO MD5 overlap against ALL protected sets (`Holdout`, `Track D`, `Blind65..84`, `Dev-48`, `Dev-96`).
    Returns `~450` job strings (`>= 42%` real share per 1,000-job shard).
    """
    from tools.headless_bb.bench_crn_search import _load_track_splits

    protected_md5s = _load_protected_md5s()
    tr_seeds = {"606", "707", "808", "909", "1010"}
    bad_seeds = ("_s101_", "_s202_", "_s303_", "_s404_", "_s505_")

    def _safe_pack(k: str, s: dict, force_mirror: bool = False) -> Optional[str]:
        kl = k.lower()
        if "player1" in kl or kl.startswith("p1_"):
            return None
        if any(bs in k for bs in bad_seeds) or "blind" in kl or "track_d" in kl:
            return None
        if _map_md5_from_snap_or_live(s) in protected_md5s:
            return None
        sc = dict(s)
        sc["g82Living"] = True
        is_mir = bool(force_mirror or sc.get("is_mirror", False) or str(sc.get("kind", "")) == "mirror")
        sc["is_mirror"] = is_mir
        sc["useUPve"] = not is_mir
        return json.dumps(sc, separators=(",", ":"))

    # 1. Dedicated 6-Origin Train sets (Gen 84 Train-216 + Gen 83 Train-144) with 2.0x Orcs/Undead oversampling!
    xorig_orcs_undead: List[str] = []
    xorig_other: List[str] = []
    xorig_pale: List[str] = []
    for fn in ("snapshots_train_gen84.json", "snapshots_train_cross_origin_gen83.json"):
        p = DATA_DIR / fn
        if not p.exists():
            continue
        raw = json.loads(p.read_text("utf-8"))
        snaps = raw.get("snapshots", raw)
        for k in sorted(snaps.keys()):
            s = snaps[k]
            packed = _safe_pack(k, s, force_mirror=False)
            if packed is None:
                continue
            orig = str(s.get("origin", "")).lower()
            is_ou = _is_orc_or_undead_snap(k, s)
            if orig == "palesovereign":
                xorig_pale.append(packed)
                if is_ou:
                    xorig_pale.append(packed)  # 2.0x Orcs/Undead
            elif is_ou:
                xorig_orcs_undead.append(packed)
                xorig_orcs_undead.append(packed)  # 2.0x Orcs/Undead
            else:
                xorig_other.append(packed)

    # 2. Historical non-protected Train splits (Pale A/C, Living Track B, FairMirror)
    all_snaps, (a_tr, _b_tr_retired, c_tr), _ = _load_track_splits()
    hist_pale: List[str] = []
    for k in sorted(list(a_tr) + list(c_tr)):
        packed = _safe_pack(k, all_snaps[k], force_mirror=False)
        if packed is not None:
            hist_pale.append(packed)

    hist_liv: List[str] = []
    liv_b_p = DATA_DIR / "snapshots_living_track_b_v1.json"
    if liv_b_p.exists():
        raw_lb = json.loads(liv_b_p.read_text("utf-8"))
        for k, s in sorted(raw_lb.get("snapshots", raw_lb).items()):
            if any(f"_s{sd}_" in k or k.endswith(f"_s{sd}") for sd in tr_seeds):
                packed = _safe_pack(k, s, force_mirror=False)
                if packed is not None:
                    hist_liv.append(packed)

    hist_mir: List[str] = []
    mv3_p = DATA_DIR / "snapshots_multi_v3.json"
    if mv3_p.exists():
        raw_m3 = json.loads(mv3_p.read_text("utf-8"))
        for k, s in sorted(raw_m3.get("snapshots", raw_m3).items()):
            if k.startswith("mirror_") and any(f"_s{sd}_" in k or k.endswith(f"_s{sd}") for sd in tr_seeds):
                packed = _safe_pack(k, s, force_mirror=True)
                if packed is not None:
                    hist_mir.append(packed)

    # 3. MD5-isolated live telemetry states (`live_telemetry_clean.json`)
    telem_pale: List[str] = []
    telem_liv: List[str] = []
    t_path = telemetry_clean_json or (DATA_DIR / "live_telemetry_clean.json")
    if t_path.exists():
        traw = json.loads(t_path.read_text("utf-8"))
        t_recs = traw.get("records", []) if isinstance(traw, dict) else []
        seen_mr = set()
        for rec in t_recs:
            live = rec.get("live")
            if not isinstance(live, dict) or not isinstance(live.get("actors"), list):
                continue
            md5_r = _map_md5_from_snap_or_live(live)
            if md5_r in protected_md5s:
                continue
            mr = (md5_r, int(rec.get("round", 0)))
            if mr in seen_mr:
                continue
            seen_mr.add(mr)
            lc = dict(live)
            lc["g82Living"] = True
            lc["isMirror"] = False
            lc["useUPve"] = True
            s_str = json.dumps(lc, separators=(",", ":"))
            if int(lc.get("oath", 0)) > 0 or any(bool(a.get("isGhost", False)) for a in lc["actors"]):
                telem_pale.append(s_str)
            else:
                telem_liv.append(s_str)

    def _tile(lst: List[str], target: int) -> List[str]:
        if not lst or target <= 0:
            return []
        out: List[str] = []
        while len(out) < target:
            out.extend(lst)
        return out[:target]

    # Balanced 6-origin + 2.0x Orcs/Undead + Mirror real pool = 450 jobs (~45% of 1,000-job shard)
    # 170 6-origin Orcs/Undead Living + 90 6-origin Other Living + 100 Pale (6-origin + hist + telem) + 40 Hist Living/Telem + 50 Mirror
    real_pool = (
        _tile(xorig_orcs_undead, 170)
        + _tile(xorig_other, 90)
        + _tile(xorig_pale + hist_pale + telem_pale[:24], 100)
        + _tile(hist_liv + telem_liv[:24], 40)
        + _tile(hist_mir, 50)
    )
    meta = {
        "protected_md5s": len(protected_md5s),
        "xorig_ou_entries": len(xorig_orcs_undead),
        "xorig_other": len(xorig_other),
        "xorig_pale_entries": len(xorig_pale),
        "hist_pale": len(hist_pale),
        "hist_liv": len(hist_liv),
        "hist_mir": len(hist_mir),
        "telem_pale": len(telem_pale),
        "telem_liv": len(telem_liv),
        "pool_total": len(real_pool),
    }
    assert len(real_pool) >= 400, f"Real train pool unexpectedly small: {meta}"
    return real_pool, meta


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


def generate_shards_g84(args) -> Tuple[List[pathlib.Path], pathlib.Path]:
    """`--gen-only`: ZERO PyTorch CUDA imports. Pure Rust 24-core + optional ORT TRT FP16 teacher."""
    import headless_bb_rs as rs
    from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference, unpack_afterstate_binary

    shard_dir = pathlib.Path(args.shard_dir)
    shard_dir.mkdir(parents=True, exist_ok=True)
    val_dir = pathlib.Path(args.val_dir)
    val_dir.mkdir(parents=True, exist_ok=True)

    # 1. Build authoritative 100% pure 64-CRN unbiased validation set on Dev-96 + independent procgen (BEFORE loading teacher!)
    val64_path = val_dir / "val_crn64_g84.zbin"
    if not val64_path.exists() or args.regen_val:
        dev_raw = json.loads((DATA_DIR / "snapshots_dev_gen84.json").read_text("utf-8"))
        dev_snaps = []
        for k in sorted(dev_raw["snapshots"].keys()):
            sc = dict(dev_raw["snapshots"][k])
            sc["g82Living"] = True
            sc["is_mirror"] = False
            sc["useUPve"] = True
            dev_snaps.append(json.dumps(sc, separators=(",", ":")))
        # Add 18 mirror snaps (distinct train seeds) for unbiased 4-eco coverage in val64
        mv3 = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))
        for k, s in sorted(mv3.get("snapshots", mv3).items()):
            if k.startswith("mirror_") and "_s606_" in k:
                sc = dict(s)
                sc["g82Living"] = True
                sc["is_mirror"] = True
                sc["useUPve"] = False
                dev_snaps.append(json.dumps(sc, separators=(",", ":")))
        t0 = time.perf_counter()
        raw_v64, n_k64, _ = rs.generate_afterstate_dataset_bytes(
            dev_snaps,
            180,    # ProcGen across all 4 ecosystems (eco_mode=5)
            6,      # nodes_per_battle (~1,400 pure 64-CRN terminal nodes!)
            0,      # STRICT ZERO PRE-SCREENING
            64,     # Pure 64-CRN real terminal across all K<=32!
            0.0,
            1.0,
            8499777,
            True,
            0.0,
            5,      # eco_mode=5 (Gen 84 6-origin + 2x Orcs/Undead + U_pve/Q_sym dual labels!)
            64,
            0.0,    # STRICT ZERO V_H BLEND
            0.0,    # STRICT ZERO DAGGER
            6,
            0,      # STRICT ZERO NN MCTS SIMS
        )
        comp64 = zlib.compress(raw_v64, level=3)
        val64_path.write_bytes(comp64)
        v_recs = unpack_afterstate_binary(raw_v64)
        print(
            f"[Val CRN64_G84 Unbiased Terminal] kept={n_k64:,} | zbin={len(comp64)/1e6:.1f}MB "
            f"({time.perf_counter()-t0:.1f}s) | {_summarize_shard_v5(v_recs)}",
            flush=True,
        )
        del v_recs, raw_v64

    # 2. Load real training pool (strictly zero overlap with Dev-96 / Blind300 / 45 historical protected sets!)
    real_pool, meta = load_gen84_real_train_pool(
        pathlib.Path(args.telemetry_json) if args.telemetry_json else None
    )
    real_pct = 100.0 * len(real_pool) / max(1, len(real_pool) + args.procgen_per_shard)
    print(
        f"[DataGen Gen84] RealPool={len(real_pool)} ({real_pct:.1f}%) + ProcGen(eco_mode=5)={args.procgen_per_shard} | "
        f"meta={meta}\n"
        f"  Params: shards={args.n_shards} nodes/battle={args.nodes_per_battle} mcts_sims={args.mcts_sims} "
        f"screen={args.n_screen} refine={args.n_refine} tight={args.n_tight} v6r={args.v6r_blend:.2f} dagger={args.dagger_prob:.2f}",
        flush=True,
    )

    shard_paths = [shard_dir / f"shard_{si:03d}.zbin" for si in range(args.n_shards)]
    need_gen = [si for si, sp in enumerate(shard_paths) if (not sp.exists()) or args.regen]
    if need_gen and (args.v6r_blend > 0.0 or args.dagger_prob > 0.0 or args.mcts_sims > 0):
        ox_p = pathlib.Path(args.teacher_onnx)
        hd_p = pathlib.Path(args.teacher_head)
        assert ox_p.exists() and hd_p.exists(), f"Missing teacher model: {ox_p} / {hd_p}"
        t_ld = time.perf_counter()
        t_inf = Gen79AfterstateInference(onnx_path=ox_p, head_path=hd_p, prefer_trt=True)
        print(
            f"[Teacher GPU Ready] {ox_p.name} + {hd_p.name} loaded in {time.perf_counter()-t_ld:.1f}s ({t_inf.ort_info})",
            flush=True,
        )

    tot_kept = 0
    t_all = time.perf_counter()
    for si in need_gen:
        sp = shard_paths[si]
        t0 = time.perf_counter()
        seed_i = int(args.seed_base) + si * 104729
        raw_b, n_kept, n_scan = rs.generate_afterstate_dataset_bytes(
            real_pool,
            args.procgen_per_shard,
            args.nodes_per_battle,
            args.n_screen,
            args.n_refine,
            args.hard_delta,
            args.quiet_keep,
            seed_i,
            True,
            CONTESTED_Q_MAX,
            5,  # eco_mode=5 (Gen 84 6-origin + 2.0x Orcs/Undead + Pure Plan B trajectory + dual-head v5 labels!)
            args.n_tight,
            args.v6r_blend,
            args.dagger_prob,
            args.leaf_horizon,
            args.mcts_sims,
        )
        comp = zlib.compress(raw_b, level=2)
        sp.write_bytes(comp)
        dt = time.perf_counter() - t0
        tot_kept += n_kept
        summ = (
            _summarize_shard_v5(unpack_afterstate_binary(raw_b))
            if (si == need_gen[0] or si == need_gen[-1] or (si + 1) % 10 == 0)
            else ""
        )
        print(
            f"  [Shard {si+1:03d}/{args.n_shards:03d}] scan={n_scan:5d} kept={n_kept:5d} "
            f"({n_kept/max(dt,0.1):.1f}/s) | zbin={len(comp)/1e6:5.1f}MB | {dt:5.1f}s "
            f"| tot_new={tot_kept:,} el={(time.perf_counter()-t_all)/60.0:.1f}m {summ}",
            flush=True,
        )
        del raw_b
    return shard_paths, val64_path


# ==============================================================================
# Exact-Python K<=32 Hard-Case Calibration (`--gen-exact-py-only`, 100% CPU!)
# ==============================================================================
def _py_ally_survive_weight(a) -> float:
    if a.is_summon or a.is_pet or a.is_non_combatant or bool(getattr(a, "is_lich", False)):
        return 0.0
    is_ch = "isChief" in a.flags
    is_av = "IsPlayerCharacter" in a.flags or bool(getattr(a, "is_player_avatar", False))
    if is_ch or "perk.lone_wolf" in a.perks:
        return 2.40
    if (
        is_av
        or "hvt_elite" in a.flags
        or "effects.champion" in a.effects
        or ("undead" not in a.flags and a.msk >= 84 and a.hp_max >= 85 and (a.body_armor_max >= 230 or "perk.duelist" in a.perks))
    ):
        return 1.65
    if "undead" not in a.flags and a.has_shield:
        return 1.35
    if "undead" not in a.flags:
        return 1.20
    if a.hp_max >= 100 or a.body_armor_max >= 150 or bool(getattr(a, "is_pale_ghost", False)):
        return 0.95
    return 0.70


def _py_enemy_threat_weight(e) -> float:
    if e.is_summon or e.is_pet or e.is_non_combatant or bool(getattr(e, "is_lich", False)):
        return 0.0
    sk = e.skills
    if "hvt_caster" in e.flags or any(x in sk for x in ("actives.raise_undead", "actives.root", "actives.insect_swarm")):
        return 1.60
    tid = str(getattr(e, "cls", getattr(e, "type_id", ""))).lower()
    if "berserker" in tid or "actives.fire_handgonne" in sk or "actives.rally_the_troops" in sk or "effects.champion" in e.effects:
        return 1.45
    if "warlord" in tid or (e.main is not None and e.main.is_2h and not e.has_shield) or ("hvt_elite" in e.flags and not e.has_shield):
        return 1.30
    if e.has_shield:
        return 0.65
    return 1.00


def _eval_py_dual_terminal(cl, is_mirror: bool) -> Tuple[float, float, int, float, float]:
    """Compute exact `(q_target, q_sym, outcome_code, ally_loss_frac, enemy_clr_frac)` at terminal Python rollout."""
    ended, winner = cl.is_battle_over()
    p_w_init = p_w_alive = e_w_init = e_w_alive = 0.0
    p_vit_s = p_vit_r = e_vit_s = e_vit_r = 0.0
    chief_p = 0.0
    # Mirror / Q_sym weights
    qp_i = qp_a = qe_i = qe_a = 0.0
    q_ch_p = q_ch_e = 0.0
    for a in cl.actors:
        if a.is_non_combatant or a.is_summon or a.is_pet or bool(getattr(a, "is_lich", False)):
            continue
        is_ch = "isChief" in a.flags
        mv = float(max(1, a.hp_max + a.body_armor_max + a.head_armor_max))
        cv = float(max(0, a.hp) + max(0, a.body_armor) + max(0, a.head_armor)) if a.alive else 0.0
        wq = 2.0 if is_ch else (0.8 if a.has_shield else (1.3 if ("hvt_caster" in a.flags or "hvt_elite" in a.flags) else 1.0))
        if a.side == 0:
            wa = _py_ally_survive_weight(a)
            p_w_init += wa
            p_vit_s += mv
            p_vit_r += cv
            qp_i += wq
            if a.alive:
                p_w_alive += wa
                qp_a += wq
                if is_ch or "perk.lone_wolf" in a.perks:
                    chief_p = 1.0
                if is_ch:
                    q_ch_p = 1.0
        else:
            we = _py_enemy_threat_weight(a)
            e_w_init += we
            e_vit_s += mv
            e_vit_r += cv
            qe_i += wq
            if a.alive:
                e_w_alive += we
                qe_a += wq
                if is_ch:
                    q_ch_e = 1.0
    s_ally = p_w_alive / max(1.0, p_w_init)
    s_enemy = e_w_alive / max(1.0, e_w_init)
    ally_loss = max(0.0, min(1.0, 1.0 - s_ally))
    enemy_clr = max(0.0, min(1.0, 1.0 - s_enemy))
    vit_p = p_vit_r / p_vit_s if p_vit_s > 0.0 else 0.0
    vit_e = e_vit_r / e_vit_s if e_vit_s > 0.0 else 0.0

    qs_p = qp_a / max(1.0, qp_i)
    qs_e = qe_a / max(1.0, qe_i)
    q_win_pts = 145.0 if (ended and winner == 0) else (-145.0 if (ended and winner == 1) else 0.0)
    q_sym = q_win_pts + 130.0 * (qs_p - qs_e) + 30.0 * (vit_p - vit_e) + 25.0 * (q_ch_p - q_ch_e)

    is_win = bool(ended and winner == 0)
    is_loss = bool(ended and winner == 1)
    out_code = 0 if is_win else (2 if is_loss else 1)
    if is_mirror:
        return q_sym, q_sym, out_code, ally_loss, enemy_clr

    win_pts = 155.0 if is_win else (-165.0 if is_loss else -70.0)
    force_ratio = p_w_alive / max(0.25, e_w_alive)
    p_win_px = 1.0 if is_win else ((0.78 + 0.22 * max(0.0, min(1.0, (force_ratio - 1.8) / 1.8))) if (not is_loss and force_ratio >= 1.8) else 0.0)
    loss_mult = (1.0 + 0.85 * max(0.0, min(1.0, (p_win_px - 0.78) / 0.22))) if p_win_px >= 0.78 else 1.0
    u_pve = win_pts + (155.0 - 155.0 * loss_mult * ally_loss) - 115.0 * s_enemy + 30.0 * (vit_p - vit_e) + 25.0 * chief_p
    return u_pve, q_sym, out_code, ally_loss, enemy_clr


def _init_py_worker_g84(snaps: Dict[str, dict], g75: Dict[str, float]) -> None:
    global _WORKER_SNAPS, _WORKER_G75
    os.environ["RAYON_NUM_THREADS"] = "1"
    os.environ["OMP_NUM_THREADS"] = "1"
    _WORKER_SNAPS = snaps
    _WORKER_G75 = g75


def _collect_py_nodes_worker_g84(job: Tuple[str, int, int, int, bool, str]) -> List[Dict[str, object]]:
    """Collect Exact-Python K<=32 CRN dual-head nodes with Pure Plan B target actions & Sequential Racing."""
    import headless_bb_rs as rs
    from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
    from tools.headless_bb.crn_search import _advance_rollout, _sync_crn_actor_seed
    from tools.headless_bb.engine import HeadlessBattle
    from tools.headless_bb.ml.ranker_net import unpack_afterstate_binary
    from tools.headless_bb.plan_b_policy import (
        PlanBRustGPUISMCTSPolicy,
        decode_rust_cand_action,
        is_pale_company,
        serialize_public_live_json,
    )
    from tools.headless_bb.policies.params import GEN83_POLICY_VERSION

    snap_key, base_seed, n_seeds, target_nodes, is_mirror, origin_tag = job
    snap = copy.deepcopy(_WORKER_SNAPS[snap_key])
    snap["g82Living"] = True
    snap["is_mirror"] = bool(is_mirror)
    g75 = _WORKER_G75

    base_pol = CrownJewelsAutopilotPolicy(g75, policy_version=GEN83_POLICY_VERSION)
    roll_pol = CrownJewelsAutopilotPolicy(g75, policy_version=GEN83_POLICY_VERSION)
    opp_pol = CrownJewelsAutopilotPolicy(g75, policy_version=GEN83_POLICY_VERSION) if is_mirror else VanillaReforgedPolicy()
    exec_helper = PlanBRustGPUISMCTSPolicy(
        g75,
        budget_ms=60,
        use_nn_prior=False,
        enable_micro_search=False,
        policy_version=GEN83_POLICY_VERSION,
        pure_plan_b_mode=True,
        max_nn_cands=32,
        use_u_pve=not is_mirror,
    )

    b = HeadlessBattle(snap, rng_seed=base_seed)
    fam_l = str(snap.get("enemy_family", "")).lower()
    eco_id = 3 if is_mirror else (2 if fam_l == "beasts" else (0 if is_pale_company(b, 0) else 1))
    out: List[Dict[str, object]] = []
    rng = np.random.default_rng(base_seed ^ 0x84A1)
    max_r_term = 40 if is_mirror else 32

    for rnd in range(1, max_r_term + 1):
        if b.is_battle_over()[0] or len(out) >= target_nodes:
            break
        b.start_new_round()
        rnd_kept = 0
        max_per_rnd = 2 if (rnd in range(2, 8) or rnd >= 18) else 1
        while b.turn_queue and not b.is_battle_over()[0] and len(out) < target_nodes:
            uid = b.turn_queue.pop(0)
            a = b.actors[uid]
            if not a.alive or a.is_turn_done:
                continue
            if a.wait_spent == 0 and not b.on_actor_turn_start(a):
                continue

            if (
                rnd_kept < max_per_rnd
                and a.side == 0
                and (a.ap >= 4 or a.can_second_wind_wait())
                and not a.is_summon
                and not a.is_pet
            ):
                n_vis_e = sum(
                    1
                    for u in b.actors
                    if u.alive and u.side == 1 and not u.is_non_combatant and u.tile >= 0 and b.is_tile_visible_to_side(u.tile, 0)
                )
                n_tot_e = sum(1 for u in b.actors if u.alive and u.side == 1 and not u.is_non_combatant)
                if n_vis_e >= 2 or (n_vis_e >= 1 and (n_tot_e <= 3 or rnd >= 16)):
                    with b.public_decision_mask():
                        live_json, rs_ruid = serialize_public_live_json(
                            b, a, max_cands=32, use_u_pve=not is_mirror
                        )
                        raw_b, k_rs, cands_meta = rs.extract_afterstate_batch_bytes(live_json, rs_ruid, 0, False)
                    if k_rs >= 2:
                        has_g84_act = any(int(cm[0]) in (35, 45, 53, 54, 55, 56) for cm in cands_meta)
                        is_clash = 2 <= rnd <= 7
                        is_endg = rnd >= 18
                        samp_p = 0.72 if (is_clash or is_endg) else (0.55 if has_g84_act else 0.30)
                        if rng.random() < samp_p:
                            rec = unpack_afterstate_binary(raw_b)[0]
                            k_eval = min(int(rec["k"]), 32)
                            actors_j = json.loads(live_json)["actors"]
                            init_core = sum(1 for u in b.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon)
                            init_brk = sum(
                                1 for u in b.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon and "undead" not in u.flags and int(u.morale) <= 1
                            )
                            n_light = min(3, n_seeds)
                            q_mat = np.full((n_seeds, k_eval), np.nan, dtype=np.float64)
                            qs_mat = np.full((n_seeds, k_eval), np.nan, dtype=np.float64)
                            pve_sum = np.zeros((k_eval, 5), dtype=np.float64)
                            r_sum = np.zeros((k_eval, 2), dtype=np.float64)
                            r_cnt = np.zeros(k_eval, dtype=np.int32)

                            def _eval_arm(si_idx: int, ci_idx: int) -> None:
                                sd = (base_seed + rnd * 1009 + uid * 37 + si_idx * 104729) & 0x7FFFFFFF
                                cl = b.clone_for_rollout(rng_seed=sd, ai_rng_seed=sd * 2654435761 + 12345)
                                a_cl = cl.actors[uid]
                                _sync_crn_actor_seed(cl, sd, a_cl)
                                kind_i, d_tile, t_local = cands_meta[ci_idx]
                                dec_k, tgt_ext, dx, dy = decode_rust_cand_action(
                                    int(kind_i), int(d_tile), int(t_local), actors_j, cl.height
                                )
                                with cl.public_decision_mask():
                                    if dec_k == 0:
                                        res_r = base_pol._step_turn_public(cl, a_cl)
                                    else:
                                        res_r = exec_helper._execute_rust_atomic_action(cl, a_cl, dec_k, tgt_ext, dx, dy, base_pol)
                                _advance_rollout(
                                    cl,
                                    uid,
                                    res_r,
                                    roll_pol,
                                    opp_pol,
                                    max_horizon_rounds=max_r_term,
                                    max_plies=9999,
                                    endgame=True,
                                    sync_seed=sd,
                                )
                                qt, qsym, ocode, aloss, eclr = _eval_py_dual_terminal(cl, is_mirror)
                                q_mat[si_idx, ci_idx] = qt
                                qs_mat[si_idx, ci_idx] = qsym
                                r_cnt[ci_idx] += 1
                                pve_sum[ci_idx, ocode] += 1.0
                                pve_sum[ci_idx, 3] += aloss
                                pve_sum[ci_idx, 4] += eclr
                                end_core = sum(1 for u in cl.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon)
                                if end_core < init_core:
                                    r_sum[ci_idx, 0] += 1.0
                                if sum(1 for u in cl.actors if u.alive and u.side == 0 and "undead" not in u.flags and int(u.morale) <= 1) > init_brk:
                                    r_sum[ci_idx, 1] += 1.0

                            for si in range(n_light):
                                for ci in range(k_eval):
                                    _eval_arm(si, ci)
                            if n_light < n_seeds:
                                lm = np.nanmean(q_mat[:n_light], axis=0)
                                top_ord = list(np.argsort(-lm))
                                keep = {0} | {int(ti) for ti in top_ord[:6]}
                                best_l = float(lm[top_ord[0]])
                                for ci in range(k_eval):
                                    if float(lm[ci]) >= best_l - 18.0:
                                        keep.add(ci)
                                for si in range(n_light, n_seeds):
                                    for ci in sorted(keep):
                                        _eval_arm(si, ci)

                            q0_full = float(np.nanmean(q_mat[:, 0]))
                            qs0_full = float(np.nanmean(qs_mat[:, 0]))
                            q_vals = np.zeros(k_eval, dtype=np.float32)
                            q_sym_vals = np.zeros(k_eval, dtype=np.float32)
                            se_vals = np.zeros(k_eval, dtype=np.float32)
                            sd_vals = np.zeros(k_eval, dtype=np.float32)
                            q_vals[0] = q0_full
                            q_sym_vals[0] = qs0_full
                            sd_vals[0] = float(np.nanstd(q_mat[:, 0], ddof=1)) if n_seeds > 1 else 0.0
                            for ci in range(1, k_eval):
                                vm = ~np.isnan(q_mat[:, ci])
                                nv = int(vm.sum())
                                dq_ci = q_mat[vm, ci] - q_mat[vm, 0]
                                dqs_ci = qs_mat[vm, ci] - qs_mat[vm, 0]
                                q_vals[ci] = q0_full + float(np.mean(dq_ci))
                                q_sym_vals[ci] = qs0_full + float(np.mean(dqs_ci))
                                sd_vals[ci] = float(np.std(q_mat[vm, ci], ddof=1)) if nv > 1 else 0.0
                                se_vals[ci] = float(np.std(dq_ci, ddof=1) / math.sqrt(float(nv))) if nv > 1 else 15.0

                            qm = float(np.max(q_vals))
                            ex = np.exp(np.clip((q_vals - qm) / SOFTMAX_TAU, -20.0, 0.0))
                            pi_vals = (ex / max(1e-9, float(ex.sum()))).astype(np.float32)
                            v_root = float(np.dot(pi_vals, q_sym_vals))
                            aux_vals = (r_sum / np.maximum(1, r_cnt)[:, None]).astype(np.float16)
                            pve_aux = (pve_sum / np.maximum(1, r_cnt)[:, None]).astype(np.float16)

                            rec["k"] = k_eval
                            rec["eco_id"] = eco_id
                            rec["origin"] = origin_tag
                            rec["round"] = rnd
                            rec["q"] = q_vals
                            rec["q_sym"] = q_sym_vals
                            rec["pi"] = pi_vals
                            rec["se"] = se_vals
                            rec["sd"] = sd_vals
                            rec["aux"] = aux_vals
                            rec["pve_aux"] = pve_aux
                            rec["v_root"] = v_root
                            rec["z_sym"] = v_root
                            rec["z_outcome"] = int(np.argmax(pve_aux[int(np.argmax(pi_vals)), :3]))
                            rec["z_ally_loss"] = float(pve_aux[int(np.argmax(pi_vals)), 3])
                            rec["z_enemy_clr"] = float(pve_aux[int(np.argmax(pi_vals)), 4])
                            rec["cand"] = rec["cand"][:k_eval].copy()
                            rec["states"] = rec["states"][: 1 + k_eval]
                            rec["is_pure_val"] = 1
                            out.append(rec)
                            rnd_kept += 1

                            # Advance trajectory using Pure Plan B best action (eliminating Plan A trajectory skew!)
                            best_ci = int(np.argmax(q_vals))
                            if best_ci > 0:
                                k_b, dt_b, tl_b = cands_meta[best_ci]
                                dec_k, tgt_ext, dx, dy = decode_rust_cand_action(
                                    int(k_b), int(dt_b), int(tl_b), actors_j, b.height
                                )
                                with b.public_decision_mask():
                                    res_best = exec_helper._execute_rust_atomic_action(b, a, dec_k, tgt_ext, dx, dy, base_pol)
                                if res_best in ("WAIT", "wait"):
                                    b.wait_actor_turn(a)
                                    continue
                                if not res_best or res_best in ("END", "HOLD_END"):
                                    a.is_turn_done = True
                                    b.on_actor_turn_end(a)
                                    continue

            pol = base_pol if a.side == 0 else opp_pol
            safety = 0
            did_wait = False
            while a.alive and not a.is_turn_done and a.can_continue_turn() and safety < 10:
                safety += 1
                if b.is_battle_over()[0]:
                    break
                r_step = pol.step_turn(b, a)
                if r_step in ("WAIT", "wait"):
                    b.wait_actor_turn(a)
                    did_wait = True
                    break
                if not r_step or r_step in ("END", "HOLD_END"):
                    a.is_turn_done = True
                    break
            if not did_wait and a.alive and not a.is_turn_done:
                a.is_turn_done = True
            if a.alive and a.is_turn_done:
                b.on_actor_turn_end(a)

    if out:
        _, z_sym_end, z_oc, z_al, z_ec = _eval_py_dual_terminal(b, is_mirror)
        for r in out:
            r["z_sym"] = float(z_sym_end)
            r["z_outcome"] = int(z_oc)
            r["z_ally_loss"] = float(z_al)
            r["z_enemy_clr"] = float(z_ec)
    return out


def generate_exact_py_g84(args) -> pathlib.Path:
    """`--gen-exact-py-only`: 100% CPU multiprocessing Exact-Python K<=32 calibration set."""
    from tools.headless_bb.cli_bench import load_gen75_anchor

    DEFAULT_VAL_DIR.mkdir(parents=True, exist_ok=True)
    protected_md5s = _load_protected_md5s()
    g75 = dict(load_gen75_anchor())

    snaps: Dict[str, dict] = {}
    jobs: List[Tuple[str, int, int, int, bool, str]] = []
    seed_ctr = 8450001
    for fn in ("snapshots_train_gen84.json", "snapshots_train_cross_origin_gen83.json"):
        p = DATA_DIR / fn
        if not p.exists():
            continue
        raw = json.loads(p.read_text("utf-8"))
        for k, s in sorted(raw.get("snapshots", raw).items()):
            if _map_md5_from_snap_or_live(s) in protected_md5s:
                continue
            snaps[k] = s
            is_ou = _is_orc_or_undead_snap(k, s)
            orig = str(s.get("origin", "Unknown"))
            jobs.append((k, seed_ctr, args.py_n_seeds, 4 if is_ou else 3, False, orig))
            seed_ctr += 101
            if is_ou:
                # 2.0x Orcs/Undead oversampling with independent seed
                jobs.append((k, seed_ctr, args.py_n_seeds, 4, False, orig))
                seed_ctr += 101

    # Add 24 Mirror jobs for balanced 4-eco coverage
    mv3 = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))
    mir_keys = [
        k for k in sorted(mv3.get("snapshots", mv3).keys())
        if k.startswith("mirror_") and any(f"_s{sd}_" in k for sd in ("606", "707", "808", "909", "1010"))
        and _map_md5_from_snap_or_live(mv3.get("snapshots", mv3)[k]) not in protected_md5s
    ]
    for mk in mir_keys[:12]:
        snaps[mk] = mv3.get("snapshots", mv3)[mk]
        for rep in range(2):
            jobs.append((mk, seed_ctr, args.py_n_seeds, 3, True, "Mirror"))
            seed_ctr += 101

    rng_j = np.random.default_rng(8455)
    rng_j.shuffle(jobs)
    if args.py_max_jobs > 0:
        jobs = jobs[: args.py_max_jobs]
    n_workers = min(args.py_workers, max(1, (os.cpu_count() or 8) - 2))
    print(f"[Exact-Py Gen84 K<=32] Running {len(jobs)} battles across {n_workers} CPU workers (n_seeds={args.py_n_seeds})...", flush=True)
    t0 = time.perf_counter()
    all_recs: List[Dict[str, object]] = []
    with concurrent.futures.ProcessPoolExecutor(
        max_workers=n_workers, initializer=_init_py_worker_g84, initargs=(snaps, g75)
    ) as ex:
        futs = [ex.submit(_collect_py_nodes_worker_g84, jb) for jb in jobs]
        for idx, fut in enumerate(concurrent.futures.as_completed(futs), 1):
            recs = fut.result()
            all_recs.extend(recs)
            if idx % 25 == 0 or idx == len(jobs):
                print(
                    f"  [Exact-Py {idx:3d}/{len(jobs)}] total_nodes={len(all_recs):,} | elapsed={time.perf_counter()-t0:.1f}s",
                    flush=True,
                )

    out_p = pathlib.Path(args.exact_py_path)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    out_p.write_bytes(zlib.compress(pickle.dumps(all_recs, protocol=pickle.HIGHEST_PROTOCOL), level=3))
    print(
        f"[Exact-Py Gen84 Done] Saved {len(all_recs):,} K<=32 dual-head nodes to {out_p} "
        f"({out_p.stat().st_size/1e6:.1f}MB, {time.perf_counter()-t0:.1f}s) | {_summarize_shard_v5(all_recs)}",
        flush=True,
    )
    return out_p


# ==============================================================================
# Pure PyTorch CUDA BF16 Dual-Head Training (`--train-only`, ZERO ORT/TRT!)
# ==============================================================================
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
        cand_pad[ni_idx, :ki] = cand_list[ni_idx]
        k_mask[ni_idx, :ki] = True
        post_eco_list.extend([eco_list[ni_idx]] * ki)

    # Assemble 6-dim aux targets for EVERY state (pre + post) so 2B/1B aux supervision covers full batch!
    aux6_post = np.concatenate(
        [np.concatenate([pa, ar[:, 1:2]], axis=-1) for pa, ar in zip(pve_aux_list, aux_risk_list)],
        axis=0,
    )  # [N_post, 6]
    aux6_pre = np.stack(
        [np.concatenate([pa, np.array([cl], dtype=np.float32)]) for pa, cl in zip(pre_pve_aux_list, pre_coll_list)],
        axis=0,
    )  # [B_nd, 6]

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


def _compute_losses_gen84(
    model,
    batch: Dict[str, object],
    use_bf16: bool = True,
    val_weight: float = 2.0,
    aux_weight: float = 1.6,
    sym_mult: float = 1.5,
    z_blend: float = 0.25,
):
    """Gen 84 Dual-Head Joint Loss:
      1. Policy KL (`pi_mcts`) + SNR-filtered Top-Rank/Arm-0 Focal Pairwise (`K<=32`, `U_pve` on PvE / `Q_sym` on Mirror),
         with 1.35x emphasis on R1-7 clash and R18-32 endgame.
      2. Strictly zero-sum `Q_sym` antisymmetric Value Head (`v_anti` 2B + `v_1b` + strong 1B-vs-2B symmetry anchor).
      3. Perspective-symmetric 6-dim `aux` head:
         - `aux[0..3]`: 3-way `(P_win, P_timeout, P_loss)` soft-CE on 2B symmetric logits AND 1B logits + strong
           1B-vs-2B flip-symmetry penalty `(l_pos[:,0]-l_neg[:,2])^2 + (l_pos[:,1]-l_neg[:,1])^2 + (l_pos[:,2]-l_neg[:,0])^2`.
         - `aux[3..5]`: `[E_ally_core_loss, E_enemy_cleared]` smooth-L1/BCE vs rollout + terminal fracs.
         - `aux[5]`: `P_collapse_next_r` BCE.
    """
    import torch
    import torch.nn.functional as F
    from tools.headless_bb.ml.ranker_net import swap_perspective_tensors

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
        h_cat = model._encode_clean_board(
            torch.cat([ent_clean, ent_s], dim=0),
            torch.cat([batch["pair"], pair_s], dim=0),
            torch.cat([glob_clean, glob_s], dim=0),
        )
        v_cat = model._eval_val_raw(h_cat)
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
        # Exact 2B perspective-symmetric 3-way logits on swap_idx
        sym_l_w = 0.5 * (ax_pos_sub[:, 0] + ax_neg_sub[:, 2])
        sym_l_t = 0.5 * (ax_pos_sub[:, 1] + ax_neg_sub[:, 1])
        sym_l_l = 0.5 * (ax_pos_sub[:, 2] + ax_neg_sub[:, 0])
        sym_logits_3_sub = torch.stack([sym_l_w, sym_l_t, sym_l_l], dim=-1)
        # 1B aux probabilities fed to DeepSets candidate scorer (matches 1B ONNX serving!)
        aux_prob_all = torch.cat([torch.softmax(ax_pos_raw[:, :3], dim=-1), torch.sigmoid(ax_pos_raw[:, 3:])], dim=-1)

        logits_raw = model.score_candidates_set(
            h_all[pre_n].unsqueeze(1),
            h_all[post_n],
            batch["cand_pad"],
            v_1b_all[pre_n].unsqueeze(1),
            v_1b_all[post_n],
            aux_prob_all[post_n],
            k_mask,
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

    # Round weighting: 1.35x on R1-7 clash & R18-32 endgame!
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
    pol_w = round_w * tier_w

    # 1. Policy KL (`pi_mcts`)
    log_p = F.log_softmax(logits_pad, dim=-1)
    pi_tgt = batch["pi_pad"].float()
    kl_per_node = -(pi_tgt * log_p.clamp(min=-20.0)).sum(dim=-1)

    # 2. SNR-Filtered Top-Rank/Arm-0 Focal Pairwise Loss (`K<=32`, uses `q_pad` = U_pve on PvE / Q_sym on Mirror!)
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

    # 3. Strictly `Q_sym` Antisymmetric Value Head Loss (`v_anti` 2B + `v_1b` + 1B-vs-2B anchor)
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

    # 4. Dual-Head 6-dim Aux Loss: 3-way (P_win, P_to, P_loss) + E_ally_loss + E_enemy_clr + P_collapse + 1B-vs-2B 3-way symmetry!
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
    # Strong 1B 3-way perspective-symmetry anchor so fast 1B ONNX satisfies |P_win(swap)-P_loss| < 1e-4..1e-3!
    ax_p_s = ax_pos_sub[:, :3].float()
    ax_n_s = ax_neg_sub[:, :3].float()
    # Center logits before matching so shift invariance doesn't distort MSE
    ax_p_c = ax_p_s - ax_p_s.mean(dim=-1, keepdim=True)
    ax_n_c = ax_n_s - ax_n_s.mean(dim=-1, keepdim=True)
    ax_n_flip = torch.stack([ax_n_c[:, 2], ax_n_c[:, 1], ax_n_c[:, 0]], dim=-1)
    sym3_logit_pen = ((ax_p_c - ax_n_flip) ** 2).mean()
    p1b_3_sub = torch.softmax(ax_p_s, dim=-1)
    p2b_3_sub = torch.softmax(l3_sym_sub, dim=-1)
    sym3_prob_pen = F.smooth_l1_loss(p1b_3_sub, p2b_3_sub.detach(), beta=0.02)

    # Continuous aux[3..5]: [E_ally_loss, E_enemy_clr, P_collapse_next_r]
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

    loss_tot = 1.00 * loss_kl + 2.30 * loss_pair + float(val_weight) * loss_val + float(aux_weight) * loss_aux6
    return loss_tot, {
        "tot": float(loss_tot.item()),
        "kl": float(loss_kl.item()),
        "pair": float(loss_pair.item()),
        "val": float(loss_val.item()),
        "aux": float(loss_aux6.item()),
        "sym_v": float(v_sym_pen.item()),
        "sym_3w": float(sym3_logit_pen.item()),
    }


def _evaluate_val_v5(model, recs: List[Dict[str, object]], device, microbatch: int = 48) -> Dict[str, float]:
    import torch
    from tools.headless_bb.ml.ranker_net import swap_perspective_tensors

    model.eval()
    pair10_ok = pair10_tot = pair10_con_ok = pair10_con_tot = 0.0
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
                logits_pad = model.score_candidates_set(
                    h_all[pre_n].unsqueeze(1),
                    h_all[post_n],
                    batch["cand_pad"],
                    v_1b_all[pre_n].unsqueeze(1),
                    v_1b_all[post_n],
                    aux_1b_all[post_n],
                    batch["k_mask"],
                )
                # Also measure 1B raw 3-way swap symmetry on pre states
                es, ps, gs = swap_perspective_tensors(batch["ent"][pre_n], batch["pair"][pre_n], batch["glob"][pre_n])
                _, _, aux_1b_sw = model.forward_board_1b(es, ps, gs)

            logits_np = logits_pad.float().cpu().numpy()
            v_pre_2b = v_2b_all[pre_n].float().cpu().numpy()
            v_pre_1b = v_1b_all[pre_n].float().cpu().numpy()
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
                ses = r.get("se")
                for a in range(k):
                    for b_i in range(k):
                        dq = float(qs[a] - qs[b_i])
                        if dq >= 10.0:
                            pair10_tot += 1.0
                            ok = 1.0 if sc[a] > sc[b_i] else (0.5 if sc[a] == sc[b_i] else 0.0)
                            pair10_ok += ok
                            if ses is not None and len(ses) == k:
                                se_ab = float(ses[b_i]) if a == 0 else (float(ses[a]) if b_i == 0 else 0.5 * float(ses[a] + ses[b_i]))
                                if dq / max(4.0, se_ab) >= 1.5:
                                    pair_snr_tot += 1.0
                                    pair_snr_ok += ok
                            if is_con:
                                pair10_con_tot += 1.0
                                pair10_con_ok += ok
                            if 0 <= eco < 4:
                                eco_p10_tot[eco] += 1.0
                                eco_p10_ok[eco] += ok

    n_nd = max(1, val_n)
    return {
        "pair_auc_10": 100.0 * pair10_ok / max(1.0, pair10_tot),
        "pair_auc_10_contested": 100.0 * pair10_con_ok / max(1.0, pair10_con_tot),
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


def _warm_start_from_ckpt(model, ckpt_path: pathlib.Path, device) -> str:
    """Warm-start Gen 84 (`F_ENT=54, aux_dim=6, dim_in=1040`) from either Gen 84 OR Gen 83 (`F_ENT=46, aux_dim=2, dim_in=1032`)."""
    import torch

    ck = torch.load(ckpt_path, map_location=device, weights_only=False)
    src = ck["state_dict"]
    dst = model.state_dict()
    copied = 0
    adapted = []
    for k, v_dst in dst.items():
        if k not in src:
            continue
        v_src = src[k]
        if v_src.shape == v_dst.shape:
            dst[k] = v_src.to(dtype=v_dst.dtype, device=v_dst.device).clone()
            copied += 1
        elif k == "ent_in.0.weight" and v_dst.shape[0] == v_src.shape[0] and v_dst.shape[1] >= v_src.shape[1]:
            w_new = torch.zeros_like(v_dst)
            w_new[:, : v_src.shape[1]] = v_src.to(dtype=v_dst.dtype, device=v_dst.device)
            dst[k] = w_new
            adapted.append(f"{k}:{tuple(v_src.shape)}->{tuple(v_dst.shape)}")
        elif k == "delta_fc1.weight" and v_dst.shape[0] == v_src.shape[0] and v_dst.shape[1] >= v_src.shape[1]:
            # Layout: [h_pre(320), h_post(320), h_diff(320), cand_k(32), cand_diff(32), v_pre(1), v_post(1), v_diff(1)] = 1027,
            # followed by aux_k[aux_dim], aux_diff[aux_dim], and is_base_arm (last col!)
            w_new = torch.zeros_like(v_dst)
            prefix_n = min(1027, v_src.shape[1] - 1, v_dst.shape[1] - 1)
            w_new[:, :prefix_n] = v_src[:, :prefix_n].to(dtype=v_dst.dtype, device=v_dst.device)
            w_new[:, -1] = v_src[:, -1].to(dtype=v_dst.dtype, device=v_dst.device)
            dst[k] = w_new
            adapted.append(f"{k}:{tuple(v_src.shape)}->{tuple(v_dst.shape)}")
        elif k in ("aux_head.3.weight", "aux_head.3.bias") and v_src.shape[0] == 2 and v_dst.shape[0] == 6:
            # Preserve row 1 (`P_collapse_next_r`) into row 5; keep small init for new 3-way & loss/clear rows 0..4
            w_new = v_dst.clone() * 0.1
            w_new[5] = v_src[1].to(dtype=v_dst.dtype, device=v_dst.device)
            dst[k] = w_new
            adapted.append(f"{k}:{tuple(v_src.shape)}->{tuple(v_dst.shape)}")
    model.load_state_dict(dst)
    return f"copied={copied}/{len(dst)}, adapted={adapted}"


def _shard_prefetch_worker(shard_paths: List[pathlib.Path], out_q: queue.Queue, stop_ev: threading.Event):
    from tools.headless_bb.ml.ranker_net import unpack_afterstate_binary

    def _load_one(sp: pathlib.Path):
        raw = zlib.decompress(sp.read_bytes())
        return sp.name, unpack_afterstate_binary(raw)

    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
        futs = []
        idx = 0
        while idx < len(shard_paths) or futs:
            if stop_ev.is_set():
                break
            while idx < len(shard_paths) and len(futs) < 3:
                futs.append(ex.submit(_load_one, shard_paths[idx]))
                idx += 1
            if futs:
                out_q.put(futs.pop(0).result())
    out_q.put(None)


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


def train_and_export_g84(args) -> None:
    """`--train-only`: 100% pure PyTorch CUDA BF16 training & ONNX/head export (`ZERO` ORT/TRT!)."""
    import torch
    import torch.nn.functional as F
    from tools.headless_bb.ml.ranker_net import (
        F_CAND,
        F_ENT,
        F_GLOBAL,
        build_gen84_afterstate_10m,
        export_afterstate_gen79_to_onnx,
        swap_perspective_tensors,
        unpack_afterstate_binary,
    )

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"[Train Gen84 Pure-PyTorch] Device={device} ({torch.cuda.get_device_name(0) if device.type == 'cuda' else 'CPU'})", flush=True)

    sdir = pathlib.Path(args.shard_dir)
    vdir = pathlib.Path(args.val_dir)
    shard_paths = sorted(sdir.glob("shard_*.zbin"))[: args.n_shards]
    if args.replay_dir and args.replay_shards > 0:
        rpaths = sorted(pathlib.Path(args.replay_dir).glob("shard_*.zbin"))[: args.replay_shards]
        shard_paths = shard_paths + rpaths
        print(f"[Replay] Mixed {len(rpaths)} replay shards -> total {len(shard_paths)} shards", flush=True)
    assert shard_paths, f"No shards found in {sdir}"

    val64_path = vdir / "val_crn64_g85.zbin"
    if not val64_path.exists():
        val64_path = vdir / "val_crn64_g84.zbin"
    assert val64_path.exists(), f"Missing unbiased validation set: {val64_path}"
    val64_recs = unpack_afterstate_binary(zlib.decompress(val64_path.read_bytes()))
    print(f"[Val CRN64_G84] {len(val64_recs):,} nodes | {_summarize_shard_v5(val64_recs)}", flush=True)

    # Optional Exact-Python K<=32 calibration records (mixed into every epoch!)
    py_tr: List[Dict[str, object]] = []
    py_val: List[Dict[str, object]] = []
    if args.exact_py_path and pathlib.Path(args.exact_py_path).exists():
        py_all = pickle.loads(zlib.decompress(pathlib.Path(args.exact_py_path).read_bytes()))
        rng_py = np.random.default_rng(8411)
        perm_py = rng_py.permutation(len(py_all))
        n_pv = max(24, int(0.12 * len(py_all)))
        py_val = [py_all[int(j)] for j in perm_py[:n_pv]]
        py_tr = [py_all[int(j)] for j in perm_py[n_pv:]]
        print(f"[Exact-Py K<=32] Loaded train={len(py_tr):,} / val={len(py_val):,}", flush=True)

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
    }
    model = build_gen84_afterstate_10m(dropout=args.dropout).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    print(f"[Model Gen84] Dual-Head Antisymmetric 320d/8H/6L/1280ff F_ENT={F_ENT} aux=6 | params={n_params:,} ({n_params/1e6:.2f}M)", flush=True)

    if args.init_ckpt and pathlib.Path(args.init_ckpt).exists():
        ws_msg = _warm_start_from_ckpt(model, pathlib.Path(args.init_ckpt), device)
        print(f"[WarmStart] From {args.init_ckpt}: {ws_msg}", flush=True)

    init_m = _evaluate_val_v5(model, val64_recs, device, microbatch=48)
    print(
        f"[Init Eval] CRN64={init_m['pair_auc_10']:.2f}%(con={init_m['pair_auc_10_contested']:.2f}% snr={init_m['pair_auc_snr']:.2f}%) "
        f"ValMAE={init_m['val_mae']:.4f} 1B2B={init_m['mae_1b_vs_2b']:.4f} P3MAE={init_m['p3_mae']:.4f} Sym3_1B={init_m['sym3_1b_mae']:.4f}",
        flush=True,
    )

    s0_n = len(unpack_afterstate_binary(zlib.decompress(shard_paths[0].read_bytes())))
    est_ep_nodes = len(shard_paths) * s0_n + len(py_tr) * int(args.py_repeat)
    steps_per_ep = max(1, est_ep_nodes // (args.microbatch * args.grad_accum))
    total_steps = max(100, steps_per_ep * args.epochs)
    warmup_steps = max(25, int(0.06 * total_steps))

    # Differential LR: faster adaptation for new F_ENT=54/aux6/delta layers, steady full-backbone unfreeze!
    fast_params = []
    base_params = []
    for nm, p in model.named_parameters():
        if nm.startswith(("ent_in.", "aux_head.", "delta_")):
            fast_params.append(p)
        else:
            base_params.append(p)
    opt = torch.optim.AdamW(
        [
            {"params": base_params, "lr": args.lr * args.backbone_lr_mult},
            {"params": fast_params, "lr": args.lr},
        ],
        weight_decay=2e-2,
        betas=(0.9, 0.98),
    )

    def lr_lambda(step: int) -> float:
        if step < warmup_steps:
            return float(step + 1) / float(warmup_steps)
        prog = min(1.0, float(step - warmup_steps) / float(max(1, total_steps - warmup_steps)))
        return 0.04 + 0.96 * 0.5 * (1.0 + math.cos(math.pi * prog))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_lambda)
    ckpt_out = pathlib.Path(args.out_ckpt)
    onnx_out = pathlib.Path(args.out_onnx)
    head_out = pathlib.Path(args.out_head)
    for frozen_tok in ("gen83_afterstate", "gen82_afterstate"):
        assert frozen_tok not in ckpt_out.name and frozen_tok not in onnx_out.name, f"Refusing to overwrite frozen {frozen_tok}!"

    best_score = -1e9
    rng = np.random.default_rng(84001)
    t_train0 = time.perf_counter()

    for ep in range(1, args.epochs + 1):
        model.train()
        order = list(shard_paths)
        rng.shuffle(order)
        ep_zb = float(args.z_blend) if ep <= max(1, args.epochs // 2) else (0.5 * float(args.z_blend) if ep < args.epochs else 0.0)

        pq: queue.Queue = queue.Queue(maxsize=2)
        stop_ev = threading.Event()
        th = threading.Thread(target=_shard_prefetch_worker, args=(order, pq, stop_ev), daemon=True)
        th.start()

        ep_t0 = time.perf_counter()
        ep_nodes = ep_states = 0
        loss_acc = {"tot": 0.0, "kl": 0.0, "pair": 0.0, "val": 0.0, "aux": 0.0, "sym_v": 0.0, "sym_3w": 0.0}
        loss_cnt = 0
        opt.zero_grad(set_to_none=True)
        accum_i = 0
        peak_vram_gb = 0.0

        def _train_on_records(recs_in: List[Dict[str, object]], cur_zb: float) -> None:
            nonlocal ep_nodes, ep_states, loss_cnt, accum_i, peak_vram_gb
            batches = _bucketed_indices(recs_in, args.microbatch, rng)
            for idxs in batches:
                sub = [recs_in[j] for j in idxs]
                tot_st = sum(1 + int(r["k"]) for r in sub)
                n_splits = max(1, (tot_st + 447) // 448)
                step_sz = max(1, (len(sub) + n_splits - 1) // n_splits)
                chunks = [sub[ci : ci + step_sz] for ci in range(0, len(sub), step_sz)] if n_splits > 1 else [sub]
                n_sub = max(1, len(sub))
                for ch in chunks:
                    if not ch:
                        continue
                    batch = _collate_microbatch_v5(ch, device)
                    loss, m = _compute_losses_gen84(
                        model,
                        batch,
                        use_bf16=(device.type == "cuda"),
                        val_weight=args.val_weight,
                        aux_weight=args.aux_weight,
                        sym_mult=args.sym_mult,
                        z_blend=cur_zb,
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

        if py_tr and args.py_repeat > 0:
            _train_on_records(py_tr * int(args.py_repeat), 0.0)

        if accum_i > 0:
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            sched.step()
            opt.zero_grad(set_to_none=True)

        v64 = _evaluate_val_v5(model, val64_recs, device, microbatch=48)
        py_s = ""
        py_auc = v64["pair_auc_10"]
        if py_val:
            pym = _evaluate_val_v5(model, py_val, device, microbatch=48)
            py_auc = pym["pair_auc_10"]
            py_s = f" | PyVal={pym['pair_auc_10']:.2f}%(top1={pym['top1_gain']:+.1f})"
        ep_dt = time.perf_counter() - ep_t0
        cur_lr = opt.param_groups[1]["lr"]
        print(
            f"[G84 Ep {ep:02d}/{args.epochs:02d} {ep_dt:5.1f}s zb={ep_zb:.2f} | nd={ep_nodes:,} st={ep_states:,} VRAM={peak_vram_gb:.2f}GB lr={cur_lr:.2e}] "
            f"L={loss_acc['tot']/max(1,loss_cnt):.3f}(kl={loss_acc['kl']/max(1,loss_cnt):.3f} pr={loss_acc['pair']/max(1,loss_cnt):.3f} "
            f"v={loss_acc['val']/max(1,loss_cnt):.3f} ax={loss_acc['aux']/max(1,loss_cnt):.3f}) | "
            f"CRN64={v64['pair_auc_10']:.2f}%(con={v64['pair_auc_10_contested']:.2f}% snr={v64['pair_auc_snr']:.2f}% "
            f"P={v64['pale_auc_10']:.1f}% L={v64['liv_auc_10']:.1f}% B={v64['beast_auc_10']:.1f}% M={v64['mirror_auc_10']:.1f}%) "
            f"Top1={v64['top1_gain']:+.2f}/{v64['oracle_gain']:+.2f} "
            f"ValMAE={v64['val_mae']:.4f} 1B2B={v64['mae_1b_vs_2b']:.4f} P3={v64['p3_mae']:.4f} Sym3={v64['sym3_1b_mae']:.4f}{py_s}",
            flush=True,
        )

        eco_min = min(v64["pale_auc_10"], v64["liv_auc_10"], v64["beast_auc_10"], v64["mirror_auc_10"])
        sel = (
            0.45 * (0.5 * v64["pair_auc_10"] + 0.5 * v64["pair_auc_10_contested"])
            + 0.20 * eco_min
            + 0.25 * py_auc
            + 0.08 * v64["top1_gain"]
            - 50.0 * v64["val_mae"]
            - 40.0 * v64["p3_mae"]
            - 120.0 * max(0.0, v64["mae_1b_vs_2b"] - 0.0045)
        )
        if sel > best_score:
            best_score = sel
            torch.save(
                {
                    "version": 9,
                    "gen": 84,
                    "arch": "HexAfterstateNetGen79_DualHead_10M",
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
            print(f"  -> Saved NEW BEST Gen84 ({ckpt_out.name}: CRN64={v64['pair_auc_10']:.2f}%, ValMAE={v64['val_mae']:.4f}, 1B2B={v64['mae_1b_vs_2b']:.4f})", flush=True)

    # Frozen-backbone 1B-vs-2B value & 3-way symmetry polish if needed
    ckpt = torch.load(ckpt_out, map_location=device, weights_only=False)
    model.load_state_dict(ckpt["state_dict"])
    if float(ckpt["val64_metrics"]["mae_1b_vs_2b"]) > 0.0045 or float(ckpt["val64_metrics"]["sym3_1b_mae"]) > 0.004:
        print("[1B-DualHead Polish] Running frozen-backbone val_head + aux_head 1B symmetry refinement...", flush=True)
        for nm, p in model.named_parameters():
            p.requires_grad = nm.startswith(("val_head.", "aux_head."))
        opt_vh = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad], lr=1.5e-4, weight_decay=1e-3)
        model.eval()
        for sp in shard_paths[:12]:
            recs_d = unpack_afterstate_binary(zlib.decompress(sp.read_bytes()))
            for idxs in _bucketed_indices(recs_d, 64, rng):
                b_d = _collate_microbatch_v5([recs_d[j] for j in idxs], device)
                with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                    _, v_anti_d, v_pos_d, v_neg_d, aux_2b_d, sym_l3_d, ax_pos_d, ax_neg_d = model.forward_board_train_g84(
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
        v64_p = _evaluate_val_v5(model, val64_recs, device, microbatch=48)
        ckpt["state_dict"] = {k: v.detach().cpu() for k, v in model.state_dict().items()}
        ckpt["val64_metrics"] = v64_p
        torch.save(ckpt, ckpt_out)
        print(
            f"  -> After Polish: CRN64={v64_p['pair_auc_10']:.2f}% ValMAE={v64_p['val_mae']:.4f} "
            f"1B2B={v64_p['mae_1b_vs_2b']:.4f} Sym3_1B={v64_p['sym3_1b_mae']:.4f}",
            flush=True,
        )

    # Clear stale TRT cache for this ONNX stem & export ONNX + G79I head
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
    print(
        f"\n=== GEN 84 TRAINING & EXPORT COMPLETE ({(time.perf_counter()-t_train0)/60.0:.1f} min) ===\n"
        f"Params={n_params:,} ({n_params/1e6:.2f}M) | Exact PyTorch 2B: |V++V-|={anti_err:.2e}, |P3_swap|={sym3_2b_err:.2e}\n"
        f"Unbiased CRN64_G84: PairAUC={bm['pair_auc_10']:.2f}% (Contested={bm['pair_auc_10_contested']:.2f}%, SNR={bm['pair_auc_snr']:.2f}%)\n"
        f"  Eco AUC: Pale={bm['pale_auc_10']:.1f}% Liv={bm['liv_auc_10']:.1f}% Beast={bm['beast_auc_10']:.1f}% Mir={bm['mirror_auc_10']:.1f}%\n"
        f"  ValMAE={bm['val_mae']:.4f} (1B={bm['val_mae_1b']:.4f}) | 1B-vs-2B MAE={bm['mae_1b_vs_2b']:.4f} | "
        f"P3_MAE={bm['p3_mae']:.4f} | Sym3_1B_MAE={bm['sym3_1b_mae']:.4f}\n"
        f"Exported: {ckpt_out.name} | {onnx_out.name} ({_sha256_file(onnx_out)[:12]}) | {head_out.name} ({_sha256_file(head_out)[:12]})",
        flush=True,
    )


def dump_pt_ref_g84(args) -> None:
    """`--dump-pt-ref`: Pure PyTorch CUDA pass dumping FP32 reference values on 32 Dev-96 boards for TRT parity check."""
    import torch
    from tools.headless_bb.ml.ranker_net import build_gen84_afterstate_10m, unpack_afterstate_binary

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    ck = torch.load(pathlib.Path(args.out_ckpt), map_location=device, weights_only=False)
    model = build_gen84_afterstate_10m(dropout=0.0).to(device)
    model.load_state_dict(ck["state_dict"])
    model.eval()

    dev_raw = json.loads((DATA_DIR / "snapshots_dev_gen84.json").read_text("utf-8"))
    # Use val64_g84 records (32 boards) to verify exact PyTorch vs TRT FP16 parity
    vdir = pathlib.Path(args.val_dir)
    vpath = vdir / "val_crn64_g85.zbin"
    if not vpath.exists():
        vpath = vdir / "val_crn64_g84.zbin"
    val_recs = unpack_afterstate_binary(zlib.decompress(vpath.read_bytes()))[:32]
    b = _collate_microbatch_v5(val_recs, device)
    pre_n = b["pre_node_idx"]
    with torch.inference_mode():
        _, vr_pt, ax_pt = model.forward_board_1b(b["ent"][pre_n], b["pair"][pre_n], b["glob"][pre_n])
        v_pt = torch.tanh(vr_pt).float().cpu().numpy()
        ax_pt_np = ax_pt.float().cpu().numpy()

    ref_p = vdir / "pt_ref_g84.npz"
    np.savez(
        ref_p,
        ent=b["ent"][pre_n].float().cpu().numpy(),
        pair=b["pair"][pre_n].float().cpu().numpy(),
        glob=b["glob"][pre_n].float().cpu().numpy(),
        v_pt=v_pt,
        ax_pt=ax_pt_np,
    )
    print(f"[Dump PT Ref] Saved 32-board FP32 PyTorch ref to {ref_p}", flush=True)


def verify_onnx_trt_g84(args) -> None:
    """`--verify-onnx-only`: Pure Rust ORT TRT FP16 pass (ZERO PyTorch CUDA!) verifying latency & 5-eco GPU symmetry."""
    import headless_bb_rs as rs
    from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference

    ox_p = pathlib.Path(args.out_onnx)
    hd_p = pathlib.Path(args.out_head)
    assert ox_p.exists() and hd_p.exists(), f"Missing exported ONNX/head: {ox_p}"

    inf = Gen79AfterstateInference(onnx_path=ox_p, head_path=hd_p, prefer_trt=True)
    print(f"[Verify TRT FP16] Loaded {ox_p.name} ({inf.ort_info})", flush=True)

    # 1. RTX 4090 TRT FP16 latency benchmark: N=64, B=64 (<= 4.5 ms) & N=64, B=128 (<= 8.8 ms)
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

    # 2. 5-eco GPU antisymmetry (`v_anti == 0.00e+00`) & 3-way symmetry (`< 1e-4` 2B exact + 1B check)
    from tools.headless_bb.engine import HeadlessBattle
    from tools.headless_bb.plan_b_policy import serialize_public_live_json

    dev_raw = json.loads((DATA_DIR / "snapshots_dev_gen84.json").read_text("utf-8"))
    snaps = dev_raw.get("snapshots", dev_raw)
    if isinstance(snaps, dict):
        items = list(sorted(snaps.items()))
    else:
        items = [(str(i), s) for i, s in enumerate(snaps)]

    max_v_anti = 0.0
    max_p3_2b = 0.0
    max_pto_2b = 0.0
    max_p3_1b = 0.0
    max_psum = 0.0
    aux_dim = 0
    seen_fams = set()
    checked = 0
    for k, s in items:
        fam = str(s.get("enemy_family", s.get("meta", {}).get("enemy_family", f"fam_{checked}")))
        if fam in seen_fams:
            continue
        seen_fams.add(fam)
        b = HeadlessBattle(s, rng_seed=42)
        actor = next((a for a in b.actors if a.alive and a.side == 0), b.actors[0])
        live_json, _ = serialize_public_live_json(b, actor)
        sym = json.loads(rs.ort_check_afterstate_dual_sym_gpu(live_json))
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
        f"=== [STAGE 3.6a RUST TRT GATES] lat={ok_lat} | sym={ok_sym} (checked={checked}, aux_dim={aux_dim}, "
        f"max_v_anti={max_v_anti:.2e}, max_p3_2b={max_p3_2b:.2e}, max_p3_1b={max_p3_1b:.4f}, max_psum={max_psum:.2e}) ===",
        flush=True,
    )
    assert ok_lat and ok_sym, "Stage 3.6a Rust TRT gate failed!"


def verify_parity_trt_g84(args) -> None:
    """`--verify-parity-only`: Pure Python ORT TRT FP16 pass (ZERO Rust ORT / PyTorch!) verifying FP32-vs-TRT parity."""
    import os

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
    vdir = pathlib.Path(args.val_dir)
    ref_p = vdir / "pt_ref_g84.npz"
    assert ox_p.exists() and ref_p.exists(), f"Missing ONNX or PT ref: {ox_p} / {ref_p}"

    ref = np.load(ref_p)
    ent_r = ref["ent"].astype(np.float32)
    pair_r = ref["pair"].astype(np.float32)
    glob_r = ref["glob"].astype(np.float32)
    v_pt = ref["v_pt"].astype(np.float32)
    ax_pt = ref["ax_pt"].astype(np.float32)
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
    print(f"[Verify Parity] Active providers={active_eps}", flush=True)
    assert "TensorrtExecutionProvider" in active_eps, f"Expected TensorrtExecutionProvider, got {active_eps}"
    _, vr_ort, ax_ort = sess.run(None, {"ent": ent_r, "pair": pair_r, "glob": glob_r})
    v_ort = np.tanh(vr_ort.astype(np.float32))
    max_val_err = float(np.abs(v_ort - v_pt).max())
    mean_val_err = float(np.abs(v_ort - v_pt).mean())
    max_aux_err = float(np.abs(ax_ort.astype(np.float32) - ax_pt).max())
    mean_aux_err = float(np.abs(ax_ort.astype(np.float32) - ax_pt).mean())
    ok_par = max_val_err <= 0.004
    print(
        f"  [PT FP32 vs TRT FP16 Parity] max_val_err={max_val_err:.5f} (mean={mean_val_err:.5f}, gate <=0.004) | "
        f"max_aux_err={max_aux_err:.5f} (mean={mean_aux_err:.5f}) | PASS={ok_par}",
        flush=True,
    )
    assert ok_par, f"Stage 3.6b TRT parity gate failed: max_val_err={max_val_err:.5f} > 0.004!"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gen-only", action="store_true")
    ap.add_argument("--gen-exact-py-only", action="store_true")
    ap.add_argument("--train-only", action="store_true")
    ap.add_argument("--dump-pt-ref", action="store_true")
    ap.add_argument("--verify-onnx-only", action="store_true")
    ap.add_argument("--verify-parity-only", action="store_true")

    ap.add_argument("--shard-dir", type=str, default=str(DEFAULT_EI1_DIR))
    ap.add_argument("--val-dir", type=str, default=str(DEFAULT_VAL_DIR))
    ap.add_argument("--replay-dir", type=str, default="")
    ap.add_argument("--replay-shards", type=int, default=0)
    ap.add_argument("--exact-py-path", type=str, default=str(EXACT_PY_G84_PATH))
    ap.add_argument("--py-n-seeds", type=int, default=16)
    ap.add_argument("--py-workers", type=int, default=16)
    ap.add_argument("--py-max-jobs", type=int, default=0)
    ap.add_argument("--py-repeat", type=int, default=2)

    ap.add_argument("--n-shards", type=int, default=64)
    ap.add_argument("--seed-base", type=int, default=8410001)
    ap.add_argument("--procgen-per-shard", type=int, default=550)
    ap.add_argument("--nodes-per-battle", type=int, default=14)
    ap.add_argument("--mcts-sims", type=int, default=20)
    ap.add_argument("--leaf-horizon", type=int, default=6)
    ap.add_argument("--n-screen", type=int, default=4)
    ap.add_argument("--n-refine", type=int, default=12)
    ap.add_argument("--n-tight", type=int, default=32)
    ap.add_argument("--v6r-blend", type=float, default=0.45)
    ap.add_argument("--dagger-prob", type=float, default=0.45)
    ap.add_argument("--hard-delta", type=float, default=8.0)
    ap.add_argument("--quiet-keep", type=float, default=0.22)
    ap.add_argument("--teacher-onnx", type=str, default=str(DATA_DIR / "gen83_afterstate_9m.onnx"))
    ap.add_argument("--teacher-head", type=str, default=str(DATA_DIR / "gen83_afterstate_head.bin"))
    ap.add_argument("--telemetry-json", type=str, default=str(DATA_DIR / "live_telemetry_clean.json"))
    ap.add_argument("--regen", action="store_true")
    ap.add_argument("--regen-val", action="store_true")

    ap.add_argument("--init-ckpt", type=str, default=str(DATA_DIR / "gen83_afterstate_9m.pt"))
    ap.add_argument("--out-ckpt", type=str, default=str(DATA_DIR / "gen84_ei1_10m.pt"))
    ap.add_argument("--out-onnx", type=str, default=str(DATA_DIR / "gen84_ei1_10m.onnx"))
    ap.add_argument("--out-head", type=str, default=str(DATA_DIR / "gen84_ei1_head.bin"))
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
    args = ap.parse_args()

    modes = [args.gen_only, args.gen_exact_py_only, args.train_only, args.dump_pt_ref, args.verify_onnx_only, args.verify_parity_only]
    if sum(1 for m in modes if m) != 1:
        raise SystemExit("ERROR: Specify exactly ONE mode flag (strict single-GPU-process isolation!).")

    if args.gen_only:
        generate_shards_g84(args)
    elif args.gen_exact_py_only:
        generate_exact_py_g84(args)
    elif args.train_only:
        train_and_export_g84(args)
    elif args.dump_pt_ref:
        dump_pt_ref_g84(args)
    elif args.verify_onnx_only:
        verify_onnx_trt_g84(args)
    elif args.verify_parity_only:
        verify_parity_trt_g84(args)


if __name__ == "__main__":
    main()
