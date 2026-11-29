"""Multi-Core Benchmark, Sim-to-Real Calibrator, Ablation, and Policy Optimizer for `headless_bb`.

Usage examples:
  python -m tools.headless_bb.cli_bench --mode symmetry --rollouts 20
  python -m tools.headless_bb.cli_bench --mode eval --rollouts 24
  python -m tools.headless_bb.cli_bench --mode ablate --rollouts 20
  python -m tools.headless_bb.cli_bench --mode optimize --iters 25 --rollouts 16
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
from typing import Dict, List, Optional, Tuple

import numpy as np

# Support both module (`python -m ...`) and direct script invocation
THIS_DIR = pathlib.Path(__file__).resolve().parent
MOD_SRC_DIR = THIS_DIR.parent.parent
if str(MOD_SRC_DIR) not in sys.path:
    sys.path.insert(0, str(MOD_SRC_DIR))

from tools.headless_bb.ai_policies import (  # noqa: E402
    DEFAULT_CROWN_PARAMS,
    CrownJewelsAutopilotPolicy,
    VanillaReforgedPolicy,
)
from tools.headless_bb.engine import HeadlessBattle  # noqa: E402

SNAP_FILE = THIS_DIR / "data" / "snapshots_v1.json"
BEST_PARAMS_FILE = THIS_DIR / "data" / "best_crown_params.json"

# Global per-worker cache so large snapshot dicts are loaded once per worker process
_WORKER_SNAPS: Dict[str, dict] = {}


def _init_worker(snap_path_str: str):
    global _WORKER_SNAPS
    data = json.loads(pathlib.Path(snap_path_str).read_text("utf-8"))
    _WORKER_SNAPS = data["snapshots"]
    # Warm up Numba JIT once in worker on first snapshot
    first_snap = next(iter(_WORKER_SNAPS.values()))
    hb = HeadlessBattle(first_snap, rng_seed=12345)
    vp = VanillaReforgedPolicy()
    hb.run_battle(vp, vp, max_rounds=2)


def _run_single_job(job: Tuple[str, int, str, Optional[Dict[str, float]], int]) -> dict:
    snap_key, rng_seed, p_policy_kind, params, max_rounds = job
    snap = _WORKER_SNAPS[snap_key]
    hb = HeadlessBattle(snap, rng_seed=rng_seed)
    e_pol = VanillaReforgedPolicy()
    if p_policy_kind == "vanilla":
        p_pol = VanillaReforgedPolicy()
    else:
        p_pol = CrownJewelsAutopilotPolicy(params)
    return hb.run_battle(p_pol, e_pol, max_rounds=max_rounds)


def summarize_results(rows: List[dict], kind_filter: str) -> dict:
    sub = [r for r in rows if r["kind"] == kind_filter]
    n = max(1, len(sub))
    hills = [r for r in sub if r["terrain"] == "hills"]
    nh = max(1, len(hills))
    return {
        "n": len(sub),
        "win_rate": sum(r["won"] for r in sub) / n,
        "hills_win_rate": sum(r["won"] for r in hills) / nh if hills else 0.0,
        "timeout_rate": sum(r["timed_out"] for r in sub) / n,
        "rounds": sum(r["rounds"] for r in sub) / n,
        "p_alive": sum(r["p_alive"] for r in sub) / n,
        "e_alive": sum(r["e_alive"] for r in sub) / n,
        "p_dead": sum(r["p_dead"] for r in sub) / n,
        "e_killed": sum(r["e_killed"] for r in sub) / n,
        "chief_rate": sum(r["chief_alive"] for r in sub) / n,
        "chief_hits": sum(r["chief_hits"] for r in sub) / n,
        "p_dmg": sum(r["p_dmg"] for r in sub) / n,
        "e_dmg": sum(r["e_dmg"] for r in sub) / n,
        "p_actual": sum(r["p_actual"] for r in sub) / n,
        "e_actual": sum(r["e_actual"] for r in sub) / n,
        "p_pole": sum(r["p_pole"] for r in sub) / n,
        "e_pole": sum(r["e_pole"] for r in sub) / n,
        "p_bolt": sum(r["p_bolt"] for r in sub) / n,
        "e_bolt": sum(r["e_bolt"] for r in sub) / n,
        "p_sw": sum(r["p_sw"] for r in sub) / n,
        "e_sw": sum(r["e_sw"] for r in sub) / n,
        "p_ff": sum(r["p_ff"] for r in sub) / n,
        "e_ff": sum(r["e_ff"] for r in sub) / n,
    }


def composite_objective(mir: dict, chp: dict) -> float:
    """Balanced multi-objective fitness combining Noble20 Fair Mirror & AI_7_Champion vs Noble20."""
    mir_score = (
        mir["win_rate"] * 100.0
        + (mir["p_alive"] - mir["e_alive"]) * 2.2
        + ((mir["p_dmg"] - mir["e_dmg"]) / 250.0)
        - mir["p_ff"] * 8.0
    )
    chp_score = (
        chp["win_rate"] * 100.0
        + chp["hills_win_rate"] * 20.0
        + chp["e_killed"] * 1.8
        - chp["p_dead"] * 3.2
        + chp["chief_rate"] * 15.0
        - chp["chief_hits"] * 0.5
        - chp["p_ff"] * 8.0
    )
    return 0.55 * mir_score + 0.45 * chp_score


def build_jobs(
    snap_keys: List[str],
    rollouts: int,
    policy_kind: str,
    params: Optional[Dict[str, float]],
    base_seed_offset: int = 0,
) -> List[Tuple[str, int, str, Optional[Dict[str, float]], int]]:
    jobs = []
    for k in snap_keys:
        max_r = 40 if k.startswith("mirror_") else 32
        for r in range(rollouts):
            rng_s = abs(hash((k, r, base_seed_offset))) % 1_000_000_007
            jobs.append((k, rng_s, policy_kind, params, max_r))
    return jobs


def print_summary_line(label: str, mir: dict, chp: Optional[dict] = None, elapsed: float = 0.0):
    m_str = (
        f"Mirror[{mir['n']}]: Win={mir['win_rate']*100:5.1f}% "
        f"Alv={mir['p_alive']:.2f}v{mir['e_alive']:.2f} "
        f"Dmg={mir['p_dmg']:.0f}v{mir['e_dmg']:.0f} "
        f"Act={mir['p_actual']:.1f}v{mir['e_actual']:.1f} "
        f"Pole={mir['p_pole']:.1f}v{mir['e_pole']:.1f} "
        f"Bolt={mir['p_bolt']:.1f}v{mir['e_bolt']:.1f} "
        f"SW={mir['p_sw']:.1f}v{mir['e_sw']:.1f} "
        f"FF={mir['p_ff']:.2f}v{mir['e_ff']:.2f} "
        f"R={mir['rounds']:.1f}"
    )
    if chp is None or chp["n"] == 0:
        print(f"{label:<28} | {m_str} ({elapsed:.2f}s)")
    else:
        c_str = (
            f"Champ[{chp['n']}]: Win={chp['win_rate']*100:5.1f}% (Hills={chp['hills_win_rate']*100:4.0f}%) "
            f"eKill={chp['e_killed']:.2f} Dead={chp['p_dead']:.2f} "
            f"Chf%={chp['chief_rate']*100:4.0f}% ChfH={chp['chief_hits']:.1f} "
            f"R={chp['rounds']:.1f}"
        )
        obj = composite_objective(mir, chp)
        print(f"{label:<28} | Obj={obj:6.2f} | {m_str} || {c_str} ({elapsed:.2f}s)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["symmetry", "eval", "ablate", "optimize"], default="eval")
    ap.add_argument("--rollouts", type=int, default=20)
    ap.add_argument("--iters", type=int, default=24)
    ap.add_argument("--workers", type=int, default=max(2, min(12, (os.cpu_count() or 8) - 2)))
    ap.add_argument("--snap", default=str(SNAP_FILE))
    args = ap.parse_args()

    snap_path = pathlib.Path(args.snap)
    if not snap_path.exists():
        raise FileNotFoundError(f"Snapshot file not found: {snap_path}")

    meta = json.loads(snap_path.read_text("utf-8"))
    all_keys = sorted(meta["snapshots"].keys())
    mirror_all = [k for k in all_keys if k.startswith("mirror_")]
    test_seeds = {"101", "202", "303", "404", "505"}
    train_seeds = {"606", "707", "808", "909", "1010"}

    test_keys = [k for k in all_keys if any(f"_s{s}_" in k for s in test_seeds)]
    train_keys = [k for k in all_keys if any(f"_s{s}_" in k for s in train_seeds)]
    if not train_keys:
        train_keys = test_keys

    print(
        f"Loaded {len(all_keys)} snapshots (test={len(test_keys)}, train={len(train_keys)}) "
        f"| Launching pool with {args.workers} workers...",
        flush=True,
    )

    t_pool = time.perf_counter()
    with concurrent.futures.ProcessPoolExecutor(
        max_workers=args.workers,
        initializer=_init_worker,
        initargs=(str(snap_path),),
    ) as pool:
        # Touch all workers so JIT warm-up completes before timing
        list(pool.map(_run_single_job, [(all_keys[0], i + 1, "vanilla", None, 2) for i in range(args.workers)]))
        print(f"Workers & Numba LLVM JIT warmed up in {time.perf_counter() - t_pool:.2f}s.", flush=True)

        if args.mode == "symmetry":
            t0 = time.perf_counter()
            jobs = build_jobs(mirror_all, args.rollouts, "vanilla", None)
            rows = list(pool.map(_run_single_job, jobs, chunksize=4))
            dt = time.perf_counter() - t0
            mir = summarize_results(rows, "mirror")
            print_summary_line("Vanilla vs Vanilla", mir, None, dt)
            print(f"Throughput: {len(rows) / max(1e-6, dt):.1f} full 20v20 battles/sec ({dt*1000/len(rows):.2f} ms/battle)")

        elif args.mode == "eval":
            params = dict(DEFAULT_CROWN_PARAMS)
            if BEST_PARAMS_FILE.exists():
                params.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))

            for label, p_kind, p_dict, keys in [
                ("Baseline Vanilla (Test)", "vanilla", None, test_keys),
                ("CrownJewels Default (Test)", "crown", DEFAULT_CROWN_PARAMS, test_keys),
                ("CrownJewels Best (Test)", "crown", params, test_keys),
                ("Baseline Vanilla (Train)", "vanilla", None, train_keys),
                ("CrownJewels Best (Train)", "crown", params, train_keys),
            ]:
                t0 = time.perf_counter()
                jobs = build_jobs(keys, args.rollouts, p_kind, p_dict)
                rows = list(pool.map(_run_single_job, jobs, chunksize=4))
                dt = time.perf_counter() - t0
                print_summary_line(label, summarize_results(rows, "mirror"), summarize_results(rows, "champ"), dt)

        elif args.mode == "ablate":
            base_p = dict(DEFAULT_CROWN_PARAMS)
            if BEST_PARAMS_FILE.exists():
                base_p.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))

            t0 = time.perf_counter()
            base_rows = list(pool.map(_run_single_job, build_jobs(all_keys, args.rollouts, "crown", base_p), chunksize=4))
            print_summary_line("Full CrownJewels (All 20)", summarize_results(base_rows, "mirror"), summarize_results(base_rows, "champ"), time.perf_counter() - t0)

            ablations = [
                ("NO_r1_even_wait", {"r1_even_wait": 0.0}),
                ("NO_zero_ff_aoe", {"zero_ff_aoe": 0.0}),
                ("NO_remove_dps_protect", {"fix_remove_dps_protect": 0.0}),
                ("NO_through_the_ranks", {"fix_through_the_ranks": 0.0}),
                ("NO_bag_hybrid_parity", {"fix_bag_hybrid_parity": 0.0}),
                ("NO_role_agent_props", {"fix_role_agent_props": 0.0}),
                ("NO_cap_focus_weight", {"cap_focus_weight": 0.0}),
                ("NO_squire_deprio", {"squire_mult": 1.0}),
                ("NO_ranged_hold_lane", {"ranged_hold_fire_lane": 0.0}),
                ("Pure Vanilla Backbone", None),
            ]
            for name, override in ablations:
                t0 = time.perf_counter()
                if override is None:
                    jobs = build_jobs(all_keys, args.rollouts, "vanilla", None)
                else:
                    p_mod = dict(base_p)
                    p_mod.update(override)
                    jobs = build_jobs(all_keys, args.rollouts, "crown", p_mod)
                rows = list(pool.map(_run_single_job, jobs, chunksize=4))
                print_summary_line(name, summarize_results(rows, "mirror"), summarize_results(rows, "champ"), time.perf_counter() - t0)

        elif args.mode == "optimize":
            rng = random.Random(20261129)
            best_p = dict(DEFAULT_CROWN_PARAMS)

            # Evaluate initial baseline on Train & Test
            t0 = time.perf_counter()
            tr_rows = list(pool.map(_run_single_job, build_jobs(train_keys, args.rollouts, "crown", best_p), chunksize=4))
            best_tr_mir = summarize_results(tr_rows, "mirror")
            best_tr_chp = summarize_results(tr_rows, "champ")
            best_obj = composite_objective(best_tr_mir, best_tr_chp)
            print_summary_line("Iter 00 [Train Init]", best_tr_mir, best_tr_chp, time.perf_counter() - t0)

            tunable_bounds = {
                "fleeing_mult": (0.04, 0.25),
                "adj_breaking_mult": (0.20, 0.65),
                "cascade_kill_bonus": (1.15, 1.85),
                "squire_mult": (0.20, 0.65),
                "cap_focus_weight": (0.10, 0.70),
                "tank_shieldwall_deprio": (0.40, 0.85),
                "sw_ev_threshold": (0.80, 1.65),
                "r1_even_wait": (0.0, 1.0),
                "ranged_hold_fire_lane": (0.0, 1.0),
                "polearm_step_hit_bonus": (1.00, 1.45),
                "flank_dps_mult": (1.15, 2.40),
                "dps_max_safe_zoc": (2.0, 4.0),
            }

            for it in range(1, args.iters + 1):
                cand_p = dict(best_p)
                # Perturb 2-3 parameters per evolutionary step (annealing sigma)
                sigma = 0.22 * (0.94 ** it)
                keys_to_mutate = rng.sample(list(tunable_bounds.keys()), k=rng.randint(2, 4))
                for mk in keys_to_mutate:
                    lo, hi = tunable_bounds[mk]
                    if mk in ("r1_even_wait", "ranged_hold_fire_lane"):
                        if rng.random() < 0.35:
                            cand_p[mk] = 1.0 - cand_p[mk]
                    elif mk == "dps_max_safe_zoc":
                        cand_p[mk] = float(rng.choice([2, 3, 4]))
                    else:
                        span = hi - lo
                        cand_p[mk] = round(min(hi, max(lo, cand_p[mk] + rng.gauss(0.0, span * sigma))), 4)

                t0 = time.perf_counter()
                rows = list(pool.map(_run_single_job, build_jobs(train_keys, args.rollouts, "crown", cand_p), chunksize=4))
                mir = summarize_results(rows, "mirror")
                chp = summarize_results(rows, "champ")
                obj = composite_objective(mir, chp)
                dt = time.perf_counter() - t0

                if obj > best_obj + 0.15:
                    best_obj = obj
                    best_p = cand_p
                    BEST_PARAMS_FILE.write_text(json.dumps(best_p, indent=2), encoding="utf-8")
                    print_summary_line(f"Iter {it:02d} *NEW BEST*", mir, chp, dt)
                elif it % 5 == 0:
                    print_summary_line(f"Iter {it:02d} (cand)", mir, chp, dt)

            BEST_PARAMS_FILE.write_text(json.dumps(best_p, indent=2), encoding="utf-8")
            print("\n=== Final Out-of-Sample Holdout Gate (Seeds 101..505) ===", flush=True)
            for lbl, pk, pd in [
                ("Vanilla Enemy AI (101..505)", "vanilla", None),
                ("CrownJewels Init (101..505)", "crown", DEFAULT_CROWN_PARAMS),
                ("CrownJewels Tuned (101..505)", "crown", best_p),
            ]:
                t0 = time.perf_counter()
                rows = list(pool.map(_run_single_job, build_jobs(test_keys, args.rollouts * 2, pk, pd, base_seed_offset=777), chunksize=4))
                print_summary_line(lbl, summarize_results(rows, "mirror"), summarize_results(rows, "champ"), time.perf_counter() - t0)
            print(f"\nSaved tuned parameters to {BEST_PARAMS_FILE}")


if __name__ == "__main__":
    main()
