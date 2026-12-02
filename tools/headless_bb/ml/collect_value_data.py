"""Phase 1B: Strict Train-Only 3-Track Rollout Leaf Data Collector.

Strictly enforces zero data leakage:
- Uses ONLY Train map seeds {606, 707, 808, 909, 1010} from Track A/B/C snapshot JSONs.
- Asserts ZERO Holdout seeds {101, 202, 303, 404, 505} and ZERO Blind seeds (9101+).
- Collects 32-dim public-observation leaf features at the exact end of 6-ply rollout continuations.
- Computes antisymmetric, 3-track-aligned terminal utility targets discounted by gamma_ep^(R_end - R_t).
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import pathlib
import random
import sys
import time
import zlib
from typing import Dict, List, Tuple

import numpy as np

THIS_DIR = pathlib.Path(__file__).resolve().parent
HEADLESS_DIR = THIS_DIR.parent
MOD_SRC_DIR = HEADLESS_DIR.parent.parent
if str(MOD_SRC_DIR) not in sys.path:
    sys.path.insert(0, str(MOD_SRC_DIR))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy  # noqa: E402
from tools.headless_bb.cli_bench import (  # noqa: E402
    EARLY_SNAP_FILE,
    PLAYER1_SNAP_FILE,
    V3_SNAP_FILE,
    filter_formal_schedule_keys,
    load_gen70_anchor,
    load_hof_anchors,
)
from tools.headless_bb.engine import HeadlessBattle  # noqa: E402
from tools.headless_bb.ml.value_features import TOTAL_FEAT_DIM  # noqa: E402
from tools.headless_bb.policies.params import DEFAULT_CROWN_PARAMS  # noqa: E402

TRAIN_SEEDS = frozenset(("606", "707", "808", "909", "1010"))
FORBIDDEN_SEEDS = frozenset(("101", "202", "303", "404", "505", "9101", "9202", "9303"))
GEN72_P1A_FILE = HEADLESS_DIR / "data" / "gen72_p1a_params.json"

_WORKER_SNAPS: Dict[str, dict] = {}


def _extract_seed_str(snap_key: str) -> str:
    for part in snap_key.split("_"):
        if part.startswith("s") and part[1:].isdigit():
            return part[1:]
    raise ValueError(f"Cannot extract map seed from snapshot key: {snap_key}")


def _init_collector_worker(snap_paths: List[str]):
    global _WORKER_SNAPS
    _WORKER_SNAPS = {}
    for sp in snap_paths:
        data = json.loads(pathlib.Path(sp).read_text("utf-8"))
        _WORKER_SNAPS.update(data["snapshots"])
    # Warm up Numba JIT once per worker
    first_snap = next(iter(_WORKER_SNAPS.values()))
    hb = HeadlessBattle(first_snap, rng_seed=42)
    vp = VanillaReforgedPolicy()
    hb.run_battle(vp, vp, max_rounds=2)


def _compute_terminal_utility(res: dict, is_mirror: bool) -> float:
    """Strictly antisymmetric terminal utility aligned with 3-track scoring."""
    won_sym = 2.0 * float(res.get("won", 0.5)) - 1.0
    vital_diff = float(res.get("p_vital_frac", 0.0)) - float(res.get("e_vital_frac", 0.0))
    p_init = max(1.0, float(res.get("p_init_start", res.get("p_alive", 0) + res.get("p_dead", 0))))
    e_init = max(1.0, float(res.get("e_init_start", res.get("e_alive", 0) + res.get("e_killed", 0))))
    alive_diff = float(res.get("p_alive", 0.0)) / p_init - float(res.get("e_alive", 0.0)) / e_init
    hp_diff = float(res.get("p_hp_frac", 0.0)) - float(res.get("e_hp_frac", 0.0))
    u = 0.50 * won_sym + 0.28 * vital_diff + 0.12 * alive_diff + 0.10 * hp_diff
    if not is_mirror and int(res.get("timed_out", 0)) > 0:
        u -= 0.10
    return float(max(-1.2, min(1.2, u)))


def _run_collect_job(job: tuple) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    (
        snap_key,
        rng_seed,
        track_id,
        seed_int,
        p_params,
        e_kind,
        e_params,
        e_ver,
        max_rounds,
        self_play_mode,
        max_samples,
        gamma_ep,
    ) = job

    snap = _WORKER_SNAPS[snap_key]
    hb = HeadlessBattle(snap, rng_seed=rng_seed)
    p_pol = CrownJewelsAutopilotPolicy(p_params, strict_frozen=False)
    if e_kind == "vanilla":
        e_pol = VanillaReforgedPolicy()
    else:
        e_pol = CrownJewelsAutopilotPolicy(e_params, strict_frozen=(e_ver != "gen72"), policy_version=e_ver)

    raw_records: List[Tuple[np.ndarray, int, int]] = []

    def _collector(feat: np.ndarray, rnd: int, persp_side: int):
        raw_records.append((feat.copy(), int(rnd), int(persp_side)))

    hb._leaf_collector = _collector
    res = hb.run_battle(p_pol, e_pol, max_rounds=max_rounds, self_play_mode=self_play_mode)
    hb._leaf_collector = None

    if not raw_records:
        return (
            np.zeros((0, TOTAL_FEAT_DIM), dtype=np.float32),
            np.zeros((0,), dtype=np.float32),
            np.zeros((0,), dtype=np.int32),
            np.zeros((0,), dtype=np.int32),
        )

    is_mirror = str(res.get("kind", "")) == "mirror"
    u_end = _compute_terminal_utility(res, is_mirror=is_mirror)
    end_round = max(1, int(res.get("rounds", 1)))

    # Evenly subsample across the battle timeline to prevent single-battle dominance
    n_raw = len(raw_records)
    if n_raw > max_samples:
        step = n_raw / float(max_samples)
        indices = [int(i * step) for i in range(max_samples)]
    else:
        indices = list(range(n_raw))

    n_out = len(indices)
    feats = np.empty((n_out, TOTAL_FEAT_DIM), dtype=np.float32)
    targets = np.empty((n_out,), dtype=np.float32)
    seeds = np.full((n_out,), seed_int, dtype=np.int32)
    tracks = np.full((n_out,), track_id, dtype=np.int32)

    for out_i, r_idx in enumerate(indices):
        f_vec, r_t, p_side = raw_records[r_idx]
        feats[out_i] = f_vec
        sign = -1.0 if p_side == 1 else 1.0
        rem_r = max(0, end_round - r_t)
        targets[out_i] = float(sign * u_end * (gamma_ep ** rem_r))

    return feats, targets, seeds, tracks


def _jitter_params(base_p: Dict[str, float], rng: random.Random) -> Dict[str, float]:
    """Mild off-policy parameter jitter so leaf value head observes suboptimal tactical states too."""
    p = dict(base_p)
    p["rollout_gamma"] = max(0.35, min(0.68, float(p.get("rollout_gamma", 0.52)) + rng.uniform(-0.12, 0.12)))
    p["sw_ev_threshold"] = max(0.85, min(1.45, float(p.get("sw_ev_threshold", 1.15)) + rng.uniform(-0.22, 0.22)))
    p["flank_dps_mult"] = max(1.30, min(2.30, float(p.get("flank_dps_mult", 1.85)) + rng.uniform(-0.35, 0.35)))
    p["cap_focus_weight"] = max(0.15, min(0.65, float(p.get("cap_focus_weight", 0.40)) + rng.uniform(-0.18, 0.18)))
    p["g65_asym_move_neg"] = max(4.0, min(16.0, float(p.get("g65_asym_move_neg", 10.0)) + rng.uniform(-4.5, 4.5)))
    return p


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True, help="Output .npz path (keep in scratch/, never commit)")
    ap.add_argument("--workers", type=int, default=max(2, min(24, (os.cpu_count() or 8) - 2)))
    ap.add_argument("--reps-a", type=int, default=14, help="Episodes per Track A PvE Train snapshot")
    ap.add_argument("--reps-mir", type=int, default=40, help="Episodes per Track A Mirror Train snapshot")
    ap.add_argument("--reps-b", type=int, default=14, help="Episodes per Track B Train snapshot")
    ap.add_argument("--reps-c", type=int, default=40, help="Episodes per Track C Train snapshot")
    ap.add_argument("--max-per-battle", type=int, default=96, help="Max subsampled leaf states per battle")
    ap.add_argument("--gamma-ep", type=float, default=0.94, help="Episodic per-round discount factor")
    args = ap.parse_args()

    # Load base Gen72_P1A policy (g72_tiny_value_head MUST be 0.0 during collection!)
    base_p = dict(DEFAULT_CROWN_PARAMS)
    if GEN72_P1A_FILE.exists():
        base_p.update(json.loads(GEN72_P1A_FILE.read_text("utf-8")))
    base_p["g72_tiny_value_head"] = 0.0

    gen70_p = load_gen70_anchor()
    hof_anchors = load_hof_anchors()

    sn_a = json.loads(V3_SNAP_FILE.read_text("utf-8"))["snapshots"]
    sn_b = json.loads(PLAYER1_SNAP_FILE.read_text("utf-8"))["snapshots"]
    sn_c = json.loads(EARLY_SNAP_FILE.read_text("utf-8"))["snapshots"]

    ka_all = filter_formal_schedule_keys(sorted(sn_a.keys()), snapshots=sn_a, assert_complete=False)
    ka_tr = [k for k in ka_all if _extract_seed_str(k) in TRAIN_SEEDS]
    kb_tr = [k for k in sorted(sn_b.keys()) if _extract_seed_str(k) in TRAIN_SEEDS]
    kc_tr = [k for k in sorted(sn_c.keys()) if _extract_seed_str(k) in TRAIN_SEEDS]

    # Strict anti-leakage assertion
    for k in ka_tr + kb_tr + kc_tr:
        s_str = _extract_seed_str(k)
        assert s_str in TRAIN_SEEDS, f"LEAKAGE DETECTED: {k} not in TRAIN_SEEDS!"
        assert s_str not in FORBIDDEN_SEEDS, f"FORBIDDEN SEED DETECTED: {k}!"

    rng = random.Random(20261202)
    jobs = []

    # Track A PvE (0) + Track A Mirror (1): PvE (Champ + Scourge) & Mirrors (self-play, vs Gen70, vs HoF)
    for k in ka_tr:
        s_int = int(_extract_seed_str(k))
        is_mir = sn_a[k].get("kind") == "mirror"
        n_reps = args.reps_mir if is_mir else args.reps_a
        for r in range(n_reps):
            rng_s = zlib.crc32(f"p1b_a2:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
            p_use = _jitter_params(base_p, rng) if (r % 4 == 3) else base_p
            if is_mir:
                if r % 3 == 0:
                    e_kind, e_p, e_ver = "crown", base_p, "gen72"
                elif r % 3 == 1:
                    e_kind, e_p, e_ver = "crown", gen70_p, "gen70"
                else:
                    _, e_kind, e_p, e_ver = hof_anchors[r % len(hof_anchors)]
                jobs.append((k, rng_s, 1, s_int, p_use, e_kind, e_p, e_ver, 36, True, args.max_per_battle, args.gamma_ep))
            else:
                jobs.append((k, rng_s, 0, s_int, p_use, "vanilla", None, "vanilla", 32, False, args.max_per_battle, args.gamma_ep))

    # Track B (2): Player 1 mid/late
    for k in kb_tr:
        s_int = int(_extract_seed_str(k))
        for r in range(args.reps_b):
            rng_s = zlib.crc32(f"p1b_b2:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
            p_use = _jitter_params(base_p, rng) if (r % 4 == 3) else base_p
            jobs.append((k, rng_s, 2, s_int, p_use, "vanilla", None, "vanilla", 32, False, args.max_per_battle, args.gamma_ep))

    # Track C (3): Early 8 small camps
    for k in kc_tr:
        s_int = int(_extract_seed_str(k))
        for r in range(args.reps_c):
            rng_s = zlib.crc32(f"p1b_c2:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
            p_use = _jitter_params(base_p, rng) if (r % 4 == 3) else base_p
            jobs.append((k, rng_s, 3, s_int, p_use, "vanilla", None, "vanilla", 32, False, args.max_per_battle, args.gamma_ep))

    print(
        f"Phase 1B Train-Only Collector: snaps A={len(ka_tr)}, B={len(kb_tr)}, C={len(kc_tr)} "
        f"| total battles={len(jobs)} | workers={args.workers}",
        flush=True,
    )
    t0 = time.perf_counter()
    snap_paths = [str(V3_SNAP_FILE), str(PLAYER1_SNAP_FILE), str(EARLY_SNAP_FILE)]
    with concurrent.futures.ProcessPoolExecutor(
        max_workers=args.workers,
        initializer=_init_collector_worker,
        initargs=(snap_paths,),
    ) as pool:
        parts = list(pool.map(_run_collect_job, jobs, chunksize=4))

    X = np.concatenate([p[0] for p in parts], axis=0)
    y = np.concatenate([p[1] for p in parts], axis=0)
    seeds = np.concatenate([p[2] for p in parts], axis=0)
    tracks = np.concatenate([p[3] for p in parts], axis=0)

    out_path = pathlib.Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(out_path, X=X, y=y, seeds=seeds, tracks=tracks)

    dt = time.perf_counter() - t0
    cnt_0 = int(np.sum(tracks == 0))
    cnt_1 = int(np.sum(tracks == 1))
    cnt_2 = int(np.sum(tracks == 2))
    cnt_3 = int(np.sum(tracks == 3))
    print(
        f"Collected {len(y):,} leaf samples in {dt:.1f}s -> {out_path}\n"
        f"  Tracks: A_PvE={cnt_0:,} ({100*cnt_0/max(1,len(y)):.1f}%), A_Mir={cnt_1:,} ({100*cnt_1/max(1,len(y)):.1f}%), "
        f"B={cnt_2:,} ({100*cnt_2/max(1,len(y)):.1f}%), C={cnt_3:,} ({100*cnt_3/max(1,len(y)):.1f}%)\n"
        f"  Seeds:  { {int(s): int(np.sum(seeds == s)) for s in sorted(set(seeds.tolist()))} }\n"
        f"  Target: mean={float(np.mean(y)):+.4f}, std={float(np.std(y)):.4f}, min={float(np.min(y)):+.3f}, max={float(np.max(y)):+.3f}",
        flush=True,
    )


if __name__ == "__main__":
    main()
