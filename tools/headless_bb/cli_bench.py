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
import zlib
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
    plains = [r for r in sub if r["terrain"] == "plains"]
    wins = [r for r in sub if r["won"] == 1 and r.get("win_rounds") is not None]
    nh = max(1, len(hills))
    np_ = max(1, len(plains))
    win_rate = sum(r["won"] for r in sub) / n
    avg_rounds = sum(r["rounds"] for r in sub) / n
    win_rounds = (sum(r["win_rounds"] for r in wins) / len(wins)) if wins else avg_rounds
    # Blend win_rounds (primary harvest-speed signal) with overall rounds so 0%-win rows still measure survival/stall pace cleanly
    eff_rounds = win_rate * win_rounds + (1.0 - win_rate) * avg_rounds
    return {
        "n": len(sub),
        "win_rate": win_rate,
        "hills_win_rate": sum(r["won"] for r in hills) / nh if hills else 0.0,
        "plains_win_rate": sum(r["won"] for r in plains) / np_ if plains else 0.0,
        "timeout_rate": sum(r["timed_out"] for r in sub) / n,
        "rounds": avg_rounds,
        "win_rounds": win_rounds,
        "eff_rounds": eff_rounds,
        "p_alive": sum(r["p_alive"] for r in sub) / n,
        "e_alive": sum(r["e_alive"] for r in sub) / n,
        "p_dead": sum(r["p_dead"] for r in sub) / n,
        "core_dead": sum(r.get("core_dead", r["p_dead"]) for r in sub) / n,
        "p_hp_frac": sum(r.get("p_hp_frac", 0.0) for r in sub) / n,
        "e_hp_frac": sum(r.get("e_hp_frac", 0.0) for r in sub) / n,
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
        "p_split_sh": sum(r.get("p_split_sh", 0) for r in sub) / n,
        "p_ff": sum(r["p_ff"] for r in sub) / n,
        "p_aoe_ff": sum(r.get("p_aoe_ff", 0) for r in sub) / n,
        "p_div_ff": sum(r.get("p_div_ff", r["p_ff"]) for r in sub) / n,
        "e_ff": sum(r["e_ff"] for r in sub) / n,
        "p_ce": sum(r.get("p_ce", 0) for r in sub) / n,
        "p_curse": sum(r.get("p_curse", 0) for r in sub) / n,
        "p_cshot": sum(r.get("p_cshot", 0) for r in sub) / n,
        "p_raise": sum(r.get("p_raise", 0) for r in sub) / n,
        "p_pet_rel": sum(r.get("p_pet_rel", 0) for r in sub) / n,
        "p_reforge": sum(r.get("p_reforge", 0) for r in sub) / n,
        "p_waits": sum(r.get("p_waits", 0) for r in sub) / n,
    }


def mir_gate_score(mir: dict) -> float:
    """Mirror gate fitness: win_rate + net survivors + residual HP quality - win_rounds/timeout - split FF."""
    return (
        mir["win_rate"] * 100.0
        + (mir["p_alive"] - mir["e_alive"]) * 2.4
        + (mir["p_hp_frac"] - mir["e_hp_frac"]) * 12.0
        - 0.35 * max(0.0, mir["win_rounds"] - 12.0)
        - 15.0 * mir["timeout_rate"]
        - 8.0 * mir["p_aoe_ff"]
        - 2.5 * mir["p_div_ff"]
    )


def undead_gate_score(g: dict) -> float:
    """Symmetric Champion / Scourge gate fitness: win_rate + min(P,H) floor + structured exchange + HP quality + Chief - speed/timeout - split FF."""
    return (
        g["win_rate"] * 100.0
        + 10.0 * min(g["plains_win_rate"], g["hills_win_rate"])
        + (g["e_killed"] * 1.9 - g["core_dead"] * 3.8)
        + (g["p_hp_frac"] - g["e_hp_frac"]) * 14.0
        + g["chief_rate"] * 14.0
        - g["chief_hits"] * 0.45
        - 0.35 * max(0.0, g["eff_rounds"] - 12.0)
        - 15.0 * g["timeout_rate"]
        - 8.0 * g["p_aoe_ff"]
        - 2.5 * g["p_div_ff"]
    )


def gate_scores(mir: dict, chp: Optional[dict] = None, scg: Optional[dict] = None) -> Tuple[float, float, float]:
    gm = mir_gate_score(mir)
    gc = undead_gate_score(chp) if (chp is not None and chp["n"] > 0) else 0.0
    gs = undead_gate_score(scg) if (scg is not None and scg["n"] > 0) else 0.0
    return gm, gc, gs


def relative_delta_eval(
    mir: dict,
    chp: dict,
    scg: dict,
    ref_mir: dict,
    ref_chp: dict,
    ref_scg: dict,
) -> Tuple[float, float, float, float, bool]:
    """Baseline-relative normalized delta + Pareto non-regression check so high-base Mirror never drowns out Undead gates."""
    gm, gc, gs = gate_scores(mir, chp, scg)
    rm, rc, rs = gate_scores(ref_mir, ref_chp, ref_scg)
    dm = gm - rm
    dc = gc - rc
    ds = gs - rs
    # Equalized marginal sensitivity across the 3 gates (up-weighting low-base Champion so +1% Champ/kill progress isn't drowned out)
    d_norm = 0.30 * dm + 0.38 * dc + 0.32 * ds
    pareto_ok = (dm >= -0.75) and (dc >= -0.50) and (ds >= -0.75) and (d_norm > 0.0)
    return dm, dc, ds, d_norm, pareto_ok


def composite_objective(mir: dict, chp: dict, scg: Optional[dict] = None) -> float:
    """Standalone absolute summary scalar (prefer `relative_delta_eval` against reference baseline when comparing candidates!)."""
    gm, gc, gs = gate_scores(mir, chp, scg)
    if scg is None or scg["n"] == 0:
        return 0.50 * gm + 0.50 * gc
    return (gm + gc + gs) / 3.0


def build_jobs(
    snap_keys: List[str],
    rollouts: int,
    policy_kind: str,
    params: Optional[Dict[str, float]],
    base_seed_offset: int = 0,
) -> List[Tuple[str, int, str, Optional[Dict[str, float]], int]]:
    jobs = []
    for k in snap_keys:
        max_r = 32
        for r in range(rollouts):
            rng_s = zlib.crc32(f"{k}:{r}:{base_seed_offset}".encode("utf-8")) & 0x7FFFFFFF
            jobs.append((k, rng_s, policy_kind, params, max_r))
    return jobs


def print_summary_line(
    label: str,
    mir: dict,
    chp: Optional[dict] = None,
    scg: Optional[dict] = None,
    elapsed: float = 0.0,
    ref: Optional[Tuple[dict, dict, dict]] = None,
):
    m_str = (
        f"Mir[{mir['n']}]: W={mir['win_rate']*100:5.1f}% "
        f"Alv={mir['p_alive']:.2f}v{mir['e_alive']:.2f} "
        f"HP={mir['p_hp_frac']*100:4.1f}%v{mir['e_hp_frac']*100:4.1f}% "
        f"SW={mir['p_sw']:.1f} Wt={mir['p_waits']:.1f} AoE/DivFF={mir['p_aoe_ff']:.2f}/{mir['p_div_ff']:.2f} "
        f"WR={mir['win_rounds']:.1f} TO={mir['timeout_rate']*100:3.0f}%"
    )
    if chp is None or chp["n"] == 0:
        print(f"{label:<26} | {m_str} ({elapsed:.2f}s)")
        return
    c_str = (
        f"Chp[{chp['n']}]: W={chp['win_rate']*100:5.1f}% (P={chp['plains_win_rate']*100:3.0f}/H={chp['hills_win_rate']*100:3.0f}) "
        f"K={chp['e_killed']:.1f} D={chp['p_dead']:.2f}(CD={chp['core_dead']:.2f}) Chf={chp['chief_rate']*100:3.0f}% "
        f"SW={chp['p_sw']:.1f} Wt={chp['p_waits']:.1f} Pet={chp['p_pet_rel']:.1f} Rfg={chp['p_reforge']:.1f} "
        f"ER={chp['eff_rounds']:.1f} TO={chp['timeout_rate']*100:3.0f}%"
    )
    if scg is None or scg["n"] == 0:
        obj = composite_objective(mir, chp)
        print(f"{label:<26} | Obj={obj:6.2f} | {m_str} || {c_str} ({elapsed:.2f}s)")
        return
    s_str = (
        f"Scg[{scg['n']}]: W={scg['win_rate']*100:5.1f}% (P={scg['plains_win_rate']*100:3.0f}/H={scg['hills_win_rate']*100:3.0f}) "
        f"K={scg['e_killed']:.1f} D={scg['p_dead']:.2f}(CD={scg['core_dead']:.2f}) Chf={scg['chief_rate']*100:3.0f}% "
        f"CE={scg['p_ce']:.1f} Cu={scg['p_curse']:.1f} CS={scg['p_cshot']:.1f} Rs={scg['p_raise']:.1f} "
        f"SW={scg['p_sw']:.1f} Wt={scg['p_waits']:.1f} ER={scg['eff_rounds']:.1f} TO={scg['timeout_rate']*100:3.0f}%"
    )
    gm, gc, gs = gate_scores(mir, chp, scg)
    obj = composite_objective(mir, chp, scg)
    hdr = f"{label:<26} | Obj={obj:6.2f} [Gm={gm:5.1f} Gc={gc:5.1f} Gs={gs:5.1f}]"
    if ref is not None:
        dm, dc, ds, d_norm, pareto_ok = relative_delta_eval(mir, chp, scg, ref[0], ref[1], ref[2])
        ptag = "PARETO_OK" if pareto_ok else "PARETO_FAIL"
        hdr += f" | dNorm={d_norm:+5.2f} (dM={dm:+5.2f} dC={dc:+5.2f} dS={ds:+5.2f}) {ptag}"
    print(f"{hdr} ({elapsed:.2f}s)\n  {m_str}\n  {c_str}\n  {s_str}", flush=True)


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
            print_summary_line("Vanilla vs Vanilla", mir, None, None, dt)
            print(f"Throughput: {len(rows) / max(1e-6, dt):.1f} full 20v20 battles/sec ({dt*1000/len(rows):.2f} ms/battle)")

        elif args.mode == "eval":
            params = dict(DEFAULT_CROWN_PARAMS)
            if BEST_PARAMS_FILE.exists():
                params.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))

            for label, p_kind, p_dict, keys in [
                ("Vanilla Enemy (Holdout)", "vanilla", None, test_keys),
                ("Gen52 Default (Holdout)", "crown", DEFAULT_CROWN_PARAMS, test_keys),
                ("Crown Best (Holdout)", "crown", params, test_keys),
                ("Vanilla Enemy (Train)", "vanilla", None, train_keys),
                ("Gen52 Default (Train)", "crown", DEFAULT_CROWN_PARAMS, train_keys),
                ("Crown Best (Train)", "crown", params, train_keys),
            ]:
                t0 = time.perf_counter()
                jobs = build_jobs(keys, args.rollouts, p_kind, p_dict)
                rows = list(pool.map(_run_single_job, jobs, chunksize=4))
                dt = time.perf_counter() - t0
                print_summary_line(
                    label,
                    summarize_results(rows, "mirror"),
                    summarize_results(rows, "champ"),
                    summarize_results(rows, "scourge"),
                    dt,
                )

        elif args.mode == "ablate":
            base_p = dict(DEFAULT_CROWN_PARAMS)

            for split_lbl, split_keys in [("TRAIN (606..1010)", train_keys), ("HOLDOUT (101..505)", test_keys)]:
                print(f"\n=== {split_lbl} ===", flush=True)
                g57_base = {
                    "outnum_tank_sync": 1.0,
                    "xbow_take_aim": 1.0,
                    "ce_high_hits": 4.0,
                    "champ_endgame_melt": 1.0,
                    "smart_lash_crush": 1.0,
                    "split_shield_ev": 1.0,
                    "ranged_high_ground": 1.0,
                    "xbow_aim_precision": 1.0,
                    "w1_guard_mid_last": 1.0,
                    "w2_uphill_relent_bait": 1.0,
                    "w3_outnum_polearm_sync": 1.0,
                    "w4_safe_stance_expire": 1.0,
                    "fix_rotation_polearm_safe": 0.0,
                    "summon_hotspot_screen": 0.0,
                    "raise_hotspot_prio": 0.0,
                    "lich_rot_breakthrough": 0.0,
                    "zombie_7ap_wait_infuse": 0.0,
                    "mentor_fat_reserve": 0.0,
                    "morale_regime_v2": 0.0,
                }
                g58_base = {
                    **g57_base,
                    "fix_rotation_polearm_safe": 1.0,
                    "summon_hotspot_screen": 1.0,
                    "raise_hotspot_prio": 1.0,
                }
                t0 = time.perf_counter()
                p_g57 = dict(base_p)
                p_g57.update(g57_base)
                rows_g57 = list(pool.map(_run_single_job, build_jobs(split_keys, args.rollouts, "crown", p_g57), chunksize=4))
                print_summary_line(
                    "0.G57_V150_BASE",
                    summarize_results(rows_g57, "mirror"),
                    summarize_results(rows_g57, "champ"),
                    summarize_results(rows_g57, "scourge"),
                    time.perf_counter() - t0,
                )

                g59_base = {
                    **g58_base,
                    "morale_regime_v2": 1.0,
                    "zombie_7ap_wait_infuse": 1.0,
                }
                t0 = time.perf_counter()
                p_g59 = dict(base_p)
                p_g59.update(g59_base)
                rows_g59 = list(pool.map(_run_single_job, build_jobs(split_keys, args.rollouts, "crown", p_g59), chunksize=4))
                ref_mir = summarize_results(rows_g59, "mirror")
                ref_chp = summarize_results(rows_g59, "champ")
                ref_scg = summarize_results(rows_g59, "scourge")
                ref_tuple = (ref_mir, ref_chp, ref_scg)
                print_summary_line("1.G59_REF_BASE", ref_mir, ref_chp, ref_scg, time.perf_counter() - t0)

                ablations = [
                    ("2.+EG_ROUTING_CLEAN", {**g59_base, "eg_routing_exec": 1.0}),
                    ("3.+MINION_MELEE_FOC", {**g59_base, "minion_smart_focus": 1.0}),
                    ("4.+BOTH_CLEAN_FOC", {**g59_base, "eg_routing_exec": 1.0, "minion_smart_focus": 1.0}),
                ]
                for name, override in ablations:
                    t0 = time.perf_counter()
                    p_mod = dict(base_p)
                    p_mod.update(override)
                    jobs = build_jobs(split_keys, args.rollouts, "crown", p_mod)
                    rows = list(pool.map(_run_single_job, jobs, chunksize=4))
                    print_summary_line(
                        name,
                        summarize_results(rows, "mirror"),
                        summarize_results(rows, "champ"),
                        summarize_results(rows, "scourge"),
                        time.perf_counter() - t0,
                        ref=ref_tuple,
                    )

        elif args.mode == "optimize":
            rng = random.Random(20261129)
            init_p = dict(DEFAULT_CROWN_PARAMS)
            if BEST_PARAMS_FILE.exists():
                init_p.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
            init_p.update({
                "zombie_7ap_wait_infuse": 1.0,
                "morale_regime_v2": 1.0,
                "eg_routing_exec": 1.0,
            })
            best_p = dict(init_p)

            t0 = time.perf_counter()
            init_rows = list(pool.map(_run_single_job, build_jobs(train_keys, args.rollouts, "crown", init_p), chunksize=4))
            init_mir = summarize_results(init_rows, "mirror")
            init_chp = summarize_results(init_rows, "champ")
            init_scg = summarize_results(init_rows, "scourge")
            ref_tr = (init_mir, init_chp, init_scg)
            best_tr_mir, best_tr_chp, best_tr_scg = init_mir, init_chp, init_scg
            best_d_norm = 0.0
            print_summary_line("Iter 00 [Ref Base Tr]", init_mir, init_chp, init_scg, time.perf_counter() - t0)

            tunable_bounds = {
                "fleeing_mult": (0.04, 0.20),
                "adj_breaking_mult": (0.25, 0.60),
                "cascade_kill_bonus": (1.20, 1.80),
                "squire_mult": (0.25, 0.60),
                "cap_focus_weight": (0.15, 0.65),
                "tank_shieldwall_deprio": (0.40, 0.80),
                "sw_ev_threshold": (0.85, 1.45),
                "ttr_blocked_mult": (0.48, 0.80),
                "polearm_step_hit_bonus": (1.05, 1.45),
                "flank_dps_mult": (1.40, 2.40),
                "dps_max_safe_zoc": (2.0, 3.0),
                "cshot_min_cluster": (3.0, 4.0),
                "curse_min_cluster": (3.0, 4.0),
                "ce_high_hits": (4.0, 5.0),
            }

            binary_keys: set = set()
            int_keys = {"dps_max_safe_zoc": [2, 3], "cshot_min_cluster": [3, 4], "curse_min_cluster": [3, 4], "ce_high_hits": [4, 5]}

            for it in range(1, args.iters + 1):
                cand_p = dict(best_p)
                sigma = 0.20 * (0.95 ** it)
                keys_to_mutate = rng.sample(list(tunable_bounds.keys()), k=rng.randint(2, 4))
                for mk in keys_to_mutate:
                    lo, hi = tunable_bounds[mk]
                    if mk in binary_keys:
                        if rng.random() < 0.35:
                            cand_p[mk] = 1.0 - cand_p[mk]
                    elif mk in int_keys:
                        cand_p[mk] = float(rng.choice(int_keys[mk]))
                    else:
                        span = hi - lo
                        cand_p[mk] = round(min(hi, max(lo, cand_p[mk] + rng.gauss(0.0, span * sigma))), 4)

                t0 = time.perf_counter()
                rows = list(pool.map(_run_single_job, build_jobs(train_keys, args.rollouts, "crown", cand_p), chunksize=4))
                mir = summarize_results(rows, "mirror")
                chp = summarize_results(rows, "champ")
                scg = summarize_results(rows, "scourge")
                dt = time.perf_counter() - t0

                _, _, _, d_norm, pareto_vs_init = relative_delta_eval(mir, chp, scg, init_mir, init_chp, init_scg)
                _, _, _, d_step, pareto_vs_best = relative_delta_eval(mir, chp, scg, best_tr_mir, best_tr_chp, best_tr_scg)
                no_win_reg = (
                    mir["win_rate"] >= init_mir["win_rate"] - 1e-6
                    and chp["win_rate"] >= init_chp["win_rate"] - 1e-6
                    and scg["win_rate"] >= init_scg["win_rate"] - 1e-6
                )

                if pareto_vs_init and pareto_vs_best and no_win_reg and d_norm > best_d_norm + 0.08 and d_step > 0.05:
                    best_d_norm = d_norm
                    best_p = cand_p
                    best_tr_mir, best_tr_chp, best_tr_scg = mir, chp, scg
                    BEST_PARAMS_FILE.write_text(json.dumps(best_p, indent=2), encoding="utf-8")
                    print_summary_line(f"Iter {it:02d} *NEW BEST*", mir, chp, scg, dt, ref=ref_tr)
                elif it % 5 == 0:
                    print_summary_line(f"Iter {it:02d} (cand)", mir, chp, scg, dt, ref=ref_tr)

            BEST_PARAMS_FILE.write_text(json.dumps(best_p, indent=2), encoding="utf-8")
            print("\n=== Final Out-of-Sample Holdout Gate (Seeds 101..505) ===", flush=True)
            t0 = time.perf_counter()
            ho_init_rows = list(pool.map(_run_single_job, build_jobs(test_keys, args.rollouts * 2, "crown", init_p, base_seed_offset=777), chunksize=4))
            ho_ref = (
                summarize_results(ho_init_rows, "mirror"),
                summarize_results(ho_init_rows, "champ"),
                summarize_results(ho_init_rows, "scourge"),
            )
            print_summary_line("Ref Base (Holdout)", ho_ref[0], ho_ref[1], ho_ref[2], time.perf_counter() - t0)
            for lbl, pk, pd in [
                ("Vanilla Enemy AI (101..505)", "vanilla", None),
                ("CrownJewels Tuned (101..505)", "crown", best_p),
            ]:
                t0 = time.perf_counter()
                rows = list(pool.map(_run_single_job, build_jobs(test_keys, args.rollouts * 2, pk, pd, base_seed_offset=777), chunksize=4))
                print_summary_line(
                    lbl,
                    summarize_results(rows, "mirror"),
                    summarize_results(rows, "champ"),
                    summarize_results(rows, "scourge"),
                    time.perf_counter() - t0,
                    ref=ho_ref if pk == "crown" else None,
                )
            print(f"\nSaved tuned parameters to {BEST_PARAMS_FILE}")


if __name__ == "__main__":
    main()
