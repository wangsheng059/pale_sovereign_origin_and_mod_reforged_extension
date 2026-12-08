#!/usr/bin/env python3
"""Gen 82 Phase 3: STRICT ONE-SHOT 3-Way Blind82 Benchmark (68 Unseen Battles, Zero Overlap vs Gen 65..81).

Compares in isolated processes on identical CRN seeds:
  1. `plana_g75` — Frozen Plan A Gen 75 (`CrownJewelsAutopilotPolicy(g75_params)`)
  2. `plana_g82` — Promoted Plan A Gen 82 (`CrownJewelsAutopilotPolicy(g75_params, policy_version=GEN82_POLICY_VERSION)`)
  3. `planb_g82` — Gen 82 Plan B (`gen82_afterstate_9m` + K=24 + Universal Adaptive Margin, `160 ms` budget)

Covers 68 sealed unseen battles (`seed_base=19101`, `0` MD5 overlap vs all 16 historical blind suites Gen 65..81):
  - 42 live snapshots (`snapshots_blind_gen82.json`): 18 Champ Pale + 18 Scourge Pale + 6 Fair Mirror
  - 20 Pure-Living / Peasant16 / GladElite12 / Beasts (`snapshots_blind_gen82_living.json`)
  - 6 Ghost + 6 upgraded-branch slices from read-only `V180_Ghost_Test.sav` (`snapshots_blind_gen82_ghost.json`)
"""
from __future__ import annotations

import argparse
import json
import math
import pathlib
import sys
import time
import zlib
from typing import Dict, List, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.cli_bench import (
    load_gen75_anchor,
    mir_gate_score,
    summarize_results,
    undead_gate_score,
)
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.policies.params import GEN82_POLICY_VERSION, GEN83_POLICY_VERSION

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def load_blind82_bundle() -> Tuple[Dict[str, dict], List[Tuple[str, str, int, bool]]]:
    """Return (snaps_by_key, jobs=[(track, key, seed, is_mirror), ...]) for all 68 Blind82 battles."""
    p_main = DATA_DIR / "snapshots_blind_gen82.json"
    p_liv = DATA_DIR / "snapshots_blind_gen82_living.json"
    p_gh = DATA_DIR / "snapshots_blind_gen82_ghost.json"
    assert p_main.exists(), f"Missing sealed Blind82 main bundle: {p_main}"
    assert p_liv.exists(), f"Missing sealed Blind82 living bundle: {p_liv}"
    assert p_gh.exists(), f"Missing sealed Blind82 ghost bundle: {p_gh}"

    d_main = json.loads(p_main.read_text("utf-8"))
    d_liv = json.loads(p_liv.read_text("utf-8"))
    d_gh = json.loads(p_gh.read_text("utf-8"))
    assert d_main.get("prior_overlap_md5_count", -1) == 0, "Blind82 main overlap != 0!"
    assert d_liv.get("prior_overlap_md5_count", -1) == 0, "Blind82 living overlap != 0!"
    assert d_gh.get("prior_overlap_md5_count", -1) == 0, "Blind82 ghost overlap != 0!"

    snaps: Dict[str, dict] = {}
    jobs: List[Tuple[str, str, int, bool]] = []

    for k in sorted(d_main["snapshots"].keys()):
        sn = d_main["snapshots"][k]
        kd = str(sn.get("kind", ""))
        is_mir = (kd == "mirror") or k.startswith("mirror_")
        if is_mir:
            trk = "B82_Mirror"
        elif kd == "champ" or k.startswith("champ_"):
            trk = "B82_Champ_Pale"
        else:
            trk = "B82_Scourge_Pale"
        pk = f"main::{k}"
        snaps[pk] = sn
        sd = (zlib.crc32(f"blind82:{pk}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append((trk, pk, sd, is_mir))

    for k in sorted(d_liv["snapshots"].keys()):
        sn = d_liv["snapshots"][k]
        tier = str(sn.get("track_b_tier", "LivingB_MidLate12"))
        if "Peasant" in tier:
            trk = "B82_Living_Peasant16"
        elif "Glad" in tier:
            trk = "B82_Living_GladElite12"
        elif "EarlyMid" in tier:
            trk = "B82_Living_EarlyMid9"
        else:
            trk = "B82_Living_MidLate12"
        pk = f"liv::{k}"
        snaps[pk] = sn
        sd = (zlib.crc32(f"blind82:{pk}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append((trk, pk, sd, False))

    for k in sorted(d_gh["snapshots"].keys()):
        sn = d_gh["snapshots"][k]
        pk = f"ghost::{k}"
        snaps[pk] = sn
        sd = (zlib.crc32(f"blind82:{pk}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000
        jobs.append(("B82_Ghost_Pale", pk, sd, False))

    assert len(jobs) == 68, f"Expected 68 Blind82 battles (42+20+6), got {len(jobs)}"
    return snaps, jobs


def _summarize_latency(lats: List[float], sims: List[int]) -> dict:
    if not lats:
        return {"nodes": 0, "p50_ms": 0.0, "p95_ms": 0.0, "p99_ms": 0.0, "max_ms": 0.0, "avg_sims": 0.0}
    s = sorted(lats)
    return {
        "nodes": len(s),
        "p50_ms": round(s[len(s) // 2], 2),
        "p95_ms": round(s[min(len(s) - 1, int(len(s) * 0.95))], 2),
        "p99_ms": round(s[min(len(s) - 1, int(len(s) * 0.99))], 2),
        "max_ms": round(s[-1], 2),
        "avg_sims": round(sum(sims) / max(1, len(sims)), 1),
    }


def run_arm(arm: str, budget_ms: int, rust_budget_ms: int, n_beliefs: int, out_json: pathlib.Path) -> dict:
    snaps, jobs = load_blind82_bundle()
    g75_params = load_gen75_anchor()

    ranker = None
    model_str = "PlanA_Gen75_CPU" if arm == "plana_g75" else "PlanA_Gen82_CPU"
    atomic_margin = 0.0
    pale_margin = 0.0
    mentor_k_mult = 1.35
    leaf_mode = 4
    leaf_blend_w = 0.20
    leaf_horizon = 2

    if arm in ("planb_g82", "planb_g83"):
        import os as _os
        from tools.headless_bb.ml.ranker_net import Gen79AfterstateInference
        from tools.headless_bb.plan_b_policy import (
            DEFAULT_ATOMIC_ACCEPT_MARGIN,
            DEFAULT_LEAF_BLEND_W,
            DEFAULT_LEAF_HORIZON,
            DEFAULT_LEAF_MODE,
            DEFAULT_MENTOR_K_MULT,
            DEFAULT_PALE_ACCEPT_MARGIN,
        )

        if arm == "planb_g82":
            _os.environ["BB_FORCE_GEN82"] = "1"
            ranker = Gen79AfterstateInference(
                onnx_path=DATA_DIR / "gen82_afterstate_9m.onnx",
                head_path=DATA_DIR / "gen82_afterstate_head.bin",
                prefer_trt=True,
            )
        else:
            _os.environ.pop("BB_FORCE_GEN82", None)
            ranker = Gen79AfterstateInference(
                onnx_path=DATA_DIR / "gen83_afterstate_9m.onnx",
                head_path=DATA_DIR / "gen83_afterstate_head.bin",
                prefer_trt=True,
            )
        atomic_margin = DEFAULT_ATOMIC_ACCEPT_MARGIN
        pale_margin = DEFAULT_PALE_ACCEPT_MARGIN
        mentor_k_mult = DEFAULT_MENTOR_K_MULT
        leaf_mode = DEFAULT_LEAF_MODE
        leaf_blend_w = DEFAULT_LEAF_BLEND_W
        leaf_horizon = DEFAULT_LEAF_HORIZON
        model_str = f"{getattr(ranker, 'onnx_path', '')} | {getattr(ranker, 'ort_info', '')}"

    print(
        f"=== [BLIND82 ONE-SHOT] arm={arm} | n={len(jobs)} | budget={budget_ms}ms (rs={rust_budget_ms}ms) "
        f"nb={n_beliefs} lm={leaf_mode} H={leaf_horizon} w={leaf_blend_w} margins=({atomic_margin}/{pale_margin}) mK={mentor_k_mult} | {model_str} ===",
        flush=True,
    )
    t_start = time.perf_counter()
    results = []
    all_lat: List[float] = []
    all_sims: List[int] = []
    tot_ov = 0
    tot_atom_nodes = 0
    tot_max_d = 0

    for idx, (trk, pk, sd, is_mir) in enumerate(jobs):
        snap = snaps[pk]
        t0 = time.perf_counter()
        opp = CrownJewelsAutopilotPolicy(g75_params) if is_mir else VanillaReforgedPolicy()
        max_r = 40 if is_mir else 32
        if arm == "plana_g75":
            pol = CrownJewelsAutopilotPolicy(g75_params)
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=max_r, self_play_mode=is_mir)
            ov, atom_nodes, max_d = 0, 0, 0
            b_lat, b_sims = [], []
        elif arm == "plana_g82":
            pol = CrownJewelsAutopilotPolicy(g75_params, policy_version=GEN82_POLICY_VERSION)
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=max_r, self_play_mode=is_mir)
            ov, atom_nodes, max_d = 0, 0, 0
            b_lat, b_sims = [], []
        else:
            from tools.headless_bb.plan_b_policy import PlanBRustGPUISMCTSPolicy

            pol = PlanBRustGPUISMCTSPolicy(
                g75_params,
                budget_ms=budget_ms,
                rust_budget_ms=rust_budget_ms,
                n_beliefs=n_beliefs,
                atomic_accept_margin=atomic_margin,
                pale_accept_margin=pale_margin,
                mentor_k_mult=mentor_k_mult,
                leaf_mode=leaf_mode,
                leaf_blend_w=leaf_blend_w,
                leaf_horizon=leaf_horizon,
                puct_max_depth=6,
                non_pale_macro_mode="off" if arm == "planb_g82" else "strict_lcb",
                ranker=ranker,
                enemy_aggro_mode=0,
                policy_version=GEN82_POLICY_VERSION if arm == "planb_g82" else GEN83_POLICY_VERSION,
            )
            res = HeadlessBattle(snap, rng_seed=sd).run_battle(pol, opp, max_rounds=max_r, self_play_mode=is_mir)
            ov = int(pol.atomic_overrides_taken)
            atom_nodes = int(pol.atomic_search_nodes)
            max_d = int(pol.max_tree_depth_seen)
            b_lat = list(pol.step_latencies_ms)
            b_sims = list(pol.sims_per_node)
            all_lat.extend(b_lat)
            all_sims.extend(b_sims)
            tot_ov += ov
            tot_atom_nodes += atom_nodes
            tot_max_d = max(tot_max_d, max_d)

        dt = time.perf_counter() - t0
        results.append(
            {
                "track": trk,
                "key": pk,
                "seed": sd,
                "is_mirror": is_mir,
                "camp": str(snap.get("camp", "")),
                "res": res,
                "wall_sec": round(dt, 2),
                "atomic_nodes": atom_nodes,
                "overrides": ov,
                "max_depth": max_d,
                "telemetry": _summarize_latency(b_lat, b_sims),
            }
        )
        if (idx + 1) % 10 == 0 or (idx + 1) == len(jobs):
            pve_so_far = [r["res"] for r in results if not r["is_mirror"]]
            mir_so_far = [r["res"] for r in results if r["is_mirror"]]
            pw = (sum(r["won"] for r in pve_so_far) / max(1, len(pve_so_far))) * 100.0 if pve_so_far else 0.0
            mw = (sum(r["won"] for r in mir_so_far) / max(1, len(mir_so_far))) * 100.0 if mir_so_far else 0.0
            print(
                f"  ... [{arm}] {idx+1:2d}/{len(jobs)} ({time.perf_counter()-t_start:5.1f}s) | "
                f"PvE_WR={pw:5.2f}% (n={len(pve_so_far)}) | Mir_WR={mw:5.2f}% (n={len(mir_so_far)}) | "
                f"Ov%={100.0*tot_ov/max(1,tot_atom_nodes):.1f}%",
                flush=True,
            )

    tel = _summarize_latency(all_lat, all_sims)
    tel["max_depth"] = tot_max_d
    tel["atomic_nodes"] = tot_atom_nodes
    tel["avg_overrides_per_battle"] = round(tot_ov / max(1, len(results)), 2)
    tel["override_rate_pct"] = round(100.0 * tot_ov / max(1, tot_atom_nodes), 2)
    tel["wall_sec"] = round(time.perf_counter() - t_start, 1)

    payload = {
        "arm": arm,
        "model": model_str,
        "budget_ms": budget_ms,
        "rust_budget_ms": rust_budget_ms,
        "n_beliefs": n_beliefs,
        "leaf_mode": leaf_mode,
        "leaf_horizon": leaf_horizon,
        "leaf_blend_w": leaf_blend_w,
        "atomic_margin": atomic_margin,
        "pale_margin": pale_margin,
        "mentor_k_mult": mentor_k_mult,
        "n_battles": len(results),
        "telemetry": tel,
        "results": results,
    }
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(
        f"DONE [{arm}] wall={tel['wall_sec']}s | P50={tel['p50_ms']}ms P95={tel['p95_ms']}ms "
        f"Max={tel['max_ms']}ms AvgSims={tel['avg_sims']} maxD={tot_max_d} Ov%={tel['override_rate_pct']}% -> {out_json}",
        flush=True,
    )
    return payload


def _paired_stats(base_rows: List[dict], cand_rows: List[dict], is_mirror: bool) -> dict:
    assert len(base_rows) == len(cand_rows)
    n = len(base_rows)
    b_res = [r["res"] for r in base_rows]
    c_res = [r["res"] for r in cand_rows]
    sb = summarize_results(b_res)
    sc = summarize_results(c_res)
    gb = mir_gate_score(sb) if is_mirror else undead_gate_score(sb)
    gc = mir_gate_score(sc) if is_mirror else undead_gate_score(sc)
    w_up, w_dn = 0, 0
    diffs = []
    for rb, rc in zip(b_res, c_res):
        wb = rb["won"] > 0.5
        wc = rc["won"] > 0.5
        if wc and not wb:
            w_up += 1
        elif wb and not wc:
            w_dn += 1
        sb_i = mir_gate_score(summarize_results([rb])) if is_mirror else undead_gate_score(summarize_results([rb]))
        sc_i = mir_gate_score(summarize_results([rc])) if is_mirror else undead_gate_score(summarize_results([rc]))
        diffs.append(sc_i - sb_i)
    mc_z = (w_up - w_dn) / math.sqrt(w_up + w_dn) if (w_up + w_dn) > 0 else 0.0
    mean_d = sum(diffs) / max(1, n)
    var_d = sum((x - mean_d) ** 2 for x in diffs) / max(1, n - 1) if n > 1 else 0.0
    t_stat = mean_d / math.sqrt(var_d / n) if (n > 1 and var_d > 1e-12) else 0.0
    return {
        "n": n,
        "base_wr": sb["win_rate"] * 100.0,
        "cand_wr": sc["win_rate"] * 100.0,
        "base_gate": gb,
        "cand_gate": gc,
        "d_gate": gc - gb,
        "base_cd": sb["core_dead"],
        "cand_cd": sc["core_dead"],
        "base_chief": sb.get("chief_surv", sb.get("chief_alive", 0.0)) * 100.0,
        "cand_chief": sc.get("chief_surv", sc.get("chief_alive", 0.0)) * 100.0,
        "flips": f"+{w_up}/-{w_dn}",
        "mcnemar_z": mc_z,
        "paired_t": t_stat,
    }


def summarize_three_way(p_g75: pathlib.Path, p_g82a: pathlib.Path, p_g82b: pathlib.Path, out_json: pathlib.Path | None = None):
    d75 = json.loads(p_g75.read_text("utf-8"))
    d82a = json.loads(p_g82a.read_text("utf-8"))
    d82b = json.loads(p_g82b.read_text("utf-8"))

    r75 = {r["key"]: r for r in d75["results"]}
    r82a = {r["key"]: r for r in d82a["results"]}
    r82b = {r["key"]: r for r in d82b["results"]}
    keys = sorted(r75.keys())
    assert set(keys) == set(r82a.keys()) == set(r82b.keys()), "Key mismatch across 3 Blind82 arms!"

    slices = [
        ("B82_Champ_Pale", lambda r: r["track"] == "B82_Champ_Pale", False),
        ("B82_Scourge_Pale", lambda r: r["track"] == "B82_Scourge_Pale", False),
        ("B82_Ghost_Pale6", lambda r: r["track"] == "B82_Ghost_Pale", False),
        ("B82_Pale_All42", lambda r: r["track"] in ("B82_Champ_Pale", "B82_Scourge_Pale", "B82_Ghost_Pale"), False),
        ("B82_Living_MidLate12", lambda r: r["track"] == "B82_Living_MidLate12", False),
        ("B82_Living_Peasant16", lambda r: r["track"] == "B82_Living_Peasant16", False),
        ("B82_Living_GladElite12", lambda r: r["track"] == "B82_Living_GladElite12", False),
        ("B82_Living_EarlyMid9", lambda r: r["track"] == "B82_Living_EarlyMid9", False),
        ("B82_Living_Beasts4", lambda r: "Beast" in r["key"], False),
        ("B82_Living_All20", lambda r: r["track"].startswith("B82_Living_"), False),
        ("B82_All_PvE62", lambda r: not r["is_mirror"], False),
        ("B82_Mirror_6", lambda r: r["is_mirror"], True),
    ]

    print("\n" + "=" * 132)
    print("STRICT ONE-SHOT 3-WAY BLIND82 SUMMARY (68 Unseen Battles: Frozen Gen75 vs PlanA Gen82 vs PlanB Gen82 9M)")
    print("=" * 132)
    hdr = (
        f"{'Slice':<24} {'n':>3} | {'G75 WR/Sc':>14} | {'G82_PlanA WR/Sc (dSc)':>23} | "
        f"{'G82_PlanB WR/Sc (v75)':>23} | {'PlanB vs PlanA (dSc, Flips, t)':>32}"
    )
    print(hdr)
    print("-" * 132)

    summary_rows = {}
    for name, pred, is_mir in slices:
        sub_k = [k for k in keys if pred(r75[k])]
        if not sub_k:
            continue
        b75 = [r75[k] for k in sub_k]
        b82a = [r82a[k] for k in sub_k]
        b82b = [r82b[k] for k in sub_k]
        sa_75 = _paired_stats(b75, b82a, is_mir)
        sb_75 = _paired_stats(b75, b82b, is_mir)
        sb_82a = _paired_stats(b82a, b82b, is_mir)
        summary_rows[name] = {
            "n": len(sub_k),
            "is_mirror": is_mir,
            "g82a_vs_g75": sa_75,
            "g82b_vs_g75": sb_75,
            "g82b_vs_g82a": sb_82a,
        }
        print(
            f"{name:<24} {len(sub_k):3d} | "
            f"{sb_75['base_wr']:5.1f}%/{sb_75['base_gate']:6.2f} | "
            f"{sa_75['cand_wr']:5.1f}%/{sa_75['cand_gate']:6.2f} ({sa_75['d_gate']:+6.2f}) | "
            f"{sb_75['cand_wr']:5.1f}%/{sb_75['cand_gate']:6.2f} ({sb_75['d_gate']:+6.2f}) | "
            f"{sb_82a['d_gate']:+6.2f} ({sb_82a['flips']:>6}, t={sb_82a['paired_t']:+5.2f})"
        )

    all_75 = [r75[k] for k in keys]
    all_82a = [r82a[k] for k in keys]
    all_82b = [r82b[k] for k in keys]
    sa_all = _paired_stats(all_75, all_82a, False)
    sb_all = _paired_stats(all_75, all_82b, False)
    sba_all = _paired_stats(all_82a, all_82b, False)
    print("-" * 132)
    print(
        f"{'B82_ALL_68 (Win/CD)':<24} {len(keys):3d} | "
        f"{sb_all['base_wr']:5.1f}%/CD={sb_all['base_cd']:.2f} | "
        f"{sa_all['cand_wr']:5.1f}%/CD={sa_all['cand_cd']:.2f} ({sa_all['flips']}) | "
        f"{sb_all['cand_wr']:5.1f}%/CD={sb_all['cand_cd']:.2f} ({sb_all['flips']}) | "
        f"PBv75 z={sb_all['mcnemar_z']:+.2f} | PBv82A {sba_all['flips']} z={sba_all['mcnemar_z']:+.2f}"
    )
    print("=" * 132)
    for lbl, d in (("Frozen_G75", d75), ("PlanA_G82", d82a), ("PlanB_G82_9M", d82b)):
        t = d["telemetry"]
        print(
            f"  {lbl:<16}: wall={t['wall_sec']:6.1f}s | nodes={t['nodes']:4d} | "
            f"P50={t['p50_ms']:5.1f}ms P95={t['p95_ms']:5.1f}ms Max={t['max_ms']:5.1f}ms | "
            f"AvgSims={t['avg_sims']:6.1f} | maxD={t['max_depth']} | Ov%={t.get('override_rate_pct', 0.0):.2f}%"
        )

    if out_json is not None:
        out_json.write_text(
            json.dumps(
                {
                    "slices": summary_rows,
                    "all_68": {
                        "g82a_vs_g75": sa_all,
                        "g82b_vs_g75": sb_all,
                        "g82b_vs_g82a": sba_all,
                    },
                    "telemetry": {
                        "plana_g75": d75["telemetry"],
                        "plana_g82": d82a["telemetry"],
                        "planb_g82": d82b["telemetry"],
                    },
                },
                indent=2,
            ),
            encoding="utf-8",
        )
        print(f"Saved 3-way Blind82 summary JSON -> {out_json}", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--arm", choices=["plana_g75", "plana_g82", "planb_g82", "planb_g83"], default="")
    ap.add_argument("--budget-ms", type=int, default=220)
    ap.add_argument("--rust-budget-ms", type=int, default=205)
    ap.add_argument("--n-beliefs", type=int, default=14)
    ap.add_argument("--out-json", type=str, default="")
    ap.add_argument("--summarize", nargs=3, metavar=("G75_JSON", "G82A_JSON", "G82B_JSON"))
    args = ap.parse_args()

    if args.summarize:
        out_p = pathlib.Path(args.out_json) if args.out_json else None
        summarize_three_way(pathlib.Path(args.summarize[0]), pathlib.Path(args.summarize[1]), pathlib.Path(args.summarize[2]), out_p)
        return

    assert args.arm and args.out_json, "Must provide --arm and --out-json (or --summarize)"
    run_arm(args.arm, args.budget_ms, args.rust_budget_ms, args.n_beliefs, pathlib.Path(args.out_json))


if __name__ == "__main__":
    main()
