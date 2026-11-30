"""Multi-Core Benchmark & Gen 64 Zero-Magic-Number 70/20/10 Mixed League Optimizer for `headless_bb`.

Usage examples:
  python -m tools.headless_bb.cli_bench --mode symmetry --rollouts 10
  python -m tools.headless_bb.cli_bench --mode eval --rollouts 12
  python -m tools.headless_bb.cli_bench --mode league --rollouts 8
  python -m tools.headless_bb.cli_bench --mode ablate --rollouts 8
  python -m tools.headless_bb.cli_bench --mode optimize --iters 20 --rollouts 8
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

MULTI_SNAP_V2_FILE = THIS_DIR / "data" / "snapshots_multi_v2.json"
MULTI_SNAP_V1_FILE = THIS_DIR / "data" / "snapshots_multi_v1.json"
SNAP_FILE = (
    MULTI_SNAP_V2_FILE
    if MULTI_SNAP_V2_FILE.exists()
    else (MULTI_SNAP_V1_FILE if MULTI_SNAP_V1_FILE.exists() else (THIS_DIR / "data" / "snapshots_v1.json"))
)
BEST_PARAMS_FILE = THIS_DIR / "data" / "best_crown_params.json"
GEN63_ANCHOR_FILE = THIS_DIR / "data" / "gen63_anchor_params.json"
GEN60_ANCHOR_FILE = THIS_DIR / "data" / "gen60_anchor_params.json"

CORE_6_CAMPS = ("Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20")
ALL_8_CAMPS = ("Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20", "Barbarian16", "Southern18")
MIRROR_3_CAMPS = ("Noble17", "Nomad20", "Barbarian16")
GEN62_6_CAMPS = ("Noble18", "Orc16", "Necro20", "Ancient16", "Goblin22", "Nomad22")
LEGACY_CAMPS = ("Noble20", "Orc18", "Necro22", "Ancient18", "Goblin24")

# Global per-worker cache so large snapshot dicts are loaded once per worker process
_WORKER_SNAPS: Dict[str, dict] = {}


def _init_worker(snap_path_str: str):
    global _WORKER_SNAPS
    data = json.loads(pathlib.Path(snap_path_str).read_text("utf-8"))
    _WORKER_SNAPS = data["snapshots"]
    first_snap = next(iter(_WORKER_SNAPS.values()))
    hb = HeadlessBattle(first_snap, rng_seed=12345)
    vp = VanillaReforgedPolicy()
    hb.run_battle(vp, vp, max_rounds=2)


def _make_policy(kind: str, params: Optional[Dict[str, float]]):
    if kind == "vanilla":
        return VanillaReforgedPolicy()
    return CrownJewelsAutopilotPolicy(params)


def _invert_away_result(raw: dict) -> dict:
    """Invert a Home battle result (`Opp` on Left vs `Cand` on Right) into `Cand`'s perspective (`Away`)."""
    won_away = 1.0 - float(raw["won"])
    out = dict(raw)
    out["won"] = won_away
    out["win_rounds"] = raw["rounds"] if won_away >= 0.99 else None
    for pk, ek in (
        ("p_alive", "e_alive"),
        ("p_hp_frac", "e_hp_frac"),
        ("p_vital_frac", "e_vital_frac"),
        ("p_dmg", "e_dmg"),
        ("p_hp_dmg", "e_hp_dmg"),
        ("p_arm_dmg", "e_arm_dmg"),
        ("p_actual", "e_actual"),
        ("p_pole", "e_pole"),
        ("p_bolt", "e_bolt"),
        ("p_bow", "e_bow"),
        ("p_sw", "e_sw"),
        ("p_split_sh", "e_split_sh"),
        ("p_ff", "e_ff"),
        ("p_aoe_ff", "e_aoe_ff"),
        ("p_div_ff", "e_div_ff"),
        ("p_waits", "e_waits"),
    ):
        if pk in raw and ek in raw:
            out[pk] = raw[ek]
            out[ek] = raw[pk]
    return out


JobSpec = Tuple[
    str,  # snap_key
    int,  # rng_seed
    str,  # p_kind
    Optional[Dict[str, float]],  # p_params
    str,  # e_kind
    Optional[Dict[str, float]],  # e_params
    int,  # max_rounds
    bool,  # self_play_mode
    bool,  # away_swap
    str,  # tag ("pve" | "sp" | "hof")
]


def _run_single_job(job: JobSpec) -> dict:
    snap_key, rng_seed, p_kind, p_params, e_kind, e_params, max_rounds, self_play_mode, away_swap, tag = job
    snap = _WORKER_SNAPS[snap_key]
    hb = HeadlessBattle(snap, rng_seed=rng_seed)
    p_pol = _make_policy(p_kind, p_params)
    e_pol = _make_policy(e_kind, e_params)
    if away_swap:
        raw = hb.run_battle(e_pol, p_pol, max_rounds=max_rounds, self_play_mode=self_play_mode)
        res = _invert_away_result(raw)
    else:
        res = hb.run_battle(p_pol, e_pol, max_rounds=max_rounds, self_play_mode=self_play_mode)
    res["league_tag"] = tag
    res["away"] = away_swap
    return res


def _primary_noble_camp(rows: List[dict]) -> str:
    for r in rows:
        if r.get("camp") == "Noble17":
            return "Noble17"
    for r in rows:
        if r.get("camp") == "Noble18":
            return "Noble18"
    return "Noble20"


def summarize_results(
    rows: List[dict],
    kind_filter: Optional[str] = None,
    camp_filter: Optional[str] = None,
    camps_subset: Optional[Tuple[str, ...]] = None,
    tag_filter: Optional[str] = None,
) -> dict:
    sub = [
        r for r in rows
        if (kind_filter is None or r["kind"] == kind_filter)
        and (camp_filter is None or r.get("camp", "Noble17") == camp_filter)
        and (camps_subset is None or r.get("camp", "Noble17") in camps_subset)
        and (tag_filter is None or r.get("league_tag", "pve") == tag_filter)
    ]
    n = max(1, len(sub))
    hills = [r for r in sub if r["terrain"] in ("hills", "mountain_camp", "hills_desert", "hills_snow")]
    plains = [r for r in sub if r["terrain"] in ("plains", "desert", "snow")]
    wins = [r for r in sub if r["won"] >= 0.99 and r.get("win_rounds") is not None]
    nh = max(1, len(hills))
    np_ = max(1, len(plains))
    win_rate = sum(float(r["won"]) for r in sub) / n
    avg_rounds = sum(r["rounds"] for r in sub) / n
    win_rounds = (sum(r["win_rounds"] for r in wins) / len(wins)) if wins else avg_rounds
    eff_rounds = win_rate * win_rounds + (1.0 - win_rate) * avg_rounds
    return {
        "n": len(sub),
        "win_rate": win_rate,
        "hills_win_rate": sum(float(r["won"]) for r in hills) / nh if hills else 0.0,
        "plains_win_rate": sum(float(r["won"]) for r in plains) / np_ if plains else 0.0,
        "timeout_rate": sum(r["timed_out"] for r in sub) / n,
        "rounds": avg_rounds,
        "win_rounds": win_rounds,
        "eff_rounds": eff_rounds,
        "p_time": sum(r.get("p_time", 0.0) for r in sub) / n,
        "p_standoff": sum(r.get("p_standoff", 0.0) for r in sub) / n,
        "standoff_k": sum(r.get("standoff_k", 0.0) for r in sub) / n,
        "p_alive": sum(r["p_alive"] for r in sub) / n,
        "e_alive": sum(r["e_alive"] for r in sub) / n,
        "p_dead": sum(r["p_dead"] for r in sub) / n,
        "core_dead": sum(r.get("core_dead", r["p_dead"]) for r in sub) / n,
        "p_hp_frac": sum(r.get("p_hp_frac", 0.0) for r in sub) / n,
        "e_hp_frac": sum(r.get("e_hp_frac", 0.0) for r in sub) / n,
        "p_vital_frac": sum(r.get("p_vital_frac", r.get("p_hp_frac", 0.0)) for r in sub) / n,
        "e_vital_frac": sum(r.get("e_vital_frac", r.get("e_hp_frac", 0.0)) for r in sub) / n,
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
    """Gen 64 zero-magic-number Mirror PvE gate fitness (endogenous `p_time` + `p_standoff`)."""
    return (
        mir["win_rate"] * 100.0
        + (mir["p_alive"] - mir["e_alive"]) * 2.4
        + (mir["p_vital_frac"] - mir["e_vital_frac"]) * 14.0
        - mir["p_time"]
        - mir["p_standoff"]
        - 12.0 * mir["timeout_rate"]
        - 8.0 * mir["p_aoe_ff"]
        - 2.5 * mir["p_div_ff"]
    )


def selfplay_gate_score(sp: dict) -> float:
    """Gen 64 Home+Away Symmetric Self-Play / HoF fitness (zero-sum head-to-head margin + anti-standoff)."""
    return (
        sp["win_rate"] * 100.0
        + (sp["p_alive"] - sp["e_alive"]) * 2.4
        + (sp["p_vital_frac"] - sp["e_vital_frac"]) * 18.0
        - 0.25 * sp["p_time"]
        - sp["p_standoff"]
        - 8.0 * sp["timeout_rate"]
        - 8.0 * sp["p_aoe_ff"]
        - 2.5 * sp["p_div_ff"]
    )


def undead_gate_score(g: dict) -> float:
    """Gen 64 Champion / Scourge PvE fitness (endogenous `R0/R_nat` smooth convex `p_time` + `p_standoff`)."""
    return (
        g["win_rate"] * 100.0
        + 10.0 * min(g["plains_win_rate"], g["hills_win_rate"])
        + (g["e_killed"] * 1.9 - g["core_dead"] * 3.8)
        + (g["p_hp_frac"] - g["e_hp_frac"]) * 14.0
        + g["chief_rate"] * 14.0
        - g["chief_hits"] * 0.45
        - g["p_time"]
        - g["p_standoff"]
        - 12.0 * g["timeout_rate"]
        - 8.0 * g["p_aoe_ff"]
        - 2.5 * g["p_div_ff"]
    )


def build_pve_jobs(
    snap_keys: List[str],
    rollouts: int,
    policy_kind: str,
    params: Optional[Dict[str, float]],
    base_seed_offset: int = 0,
) -> List[JobSpec]:
    jobs: List[JobSpec] = []
    for k in snap_keys:
        max_r = 40 if k.startswith("mirror_") else 32
        for r in range(rollouts):
            rng_s = zlib.crc32(f"{k}:{r}:{base_seed_offset}".encode("utf-8")) & 0x7FFFFFFF
            jobs.append((k, rng_s, policy_kind, params, "vanilla", None, max_r, False, False, "pve"))
    return jobs


def build_mixed_league_jobs(
    split_keys: List[str],
    rollouts: int,
    cand_params: Dict[str, float],
    best_params: Dict[str, float],
    hof_anchors: List[Tuple[str, str, Optional[Dict[str, float]]]],
    base_seed_offset: int = 0,
) -> List[JobSpec]:
    """Build exact 70% PvE + 20% Home/Away Self-Play vs Best + 10% Home/Away HoF League jobs."""
    jobs = build_pve_jobs(split_keys, rollouts, "crown", cand_params, base_seed_offset=base_seed_offset)
    mirror_keys = [k for k in split_keys if k.startswith("mirror_")]
    sp_rollouts = max(1, rollouts // 2)  # Home + Away doubles game count -> matches rollout budget cleanly!
    hof_rollouts = max(1, rollouts // 4)

    # 20% Self-Play Layer: exact Home + Away pairs on identical `(Camp, Seed, rng_seed)` vs Current Best!
    for k in mirror_keys:
        for r in range(sp_rollouts):
            rng_s = zlib.crc32(f"sp:{k}:{r}:{base_seed_offset}".encode("utf-8")) & 0x7FFFFFFF
            jobs.append((k, rng_s, "crown", cand_params, "crown", best_params, 40, True, False, "sp"))
            jobs.append((k, rng_s, "crown", cand_params, "crown", best_params, 40, True, True, "sp"))

    # 10% Hall-of-Fame Layer: Home + Away pairs vs `{VanillaReforged, Gen60_Anchor, Gen63_Anchor}`!
    for hof_name, hof_kind, hof_p in hof_anchors:
        for k in mirror_keys:
            for r in range(hof_rollouts):
                rng_s = zlib.crc32(f"hof:{hof_name}:{k}:{r}:{base_seed_offset}".encode("utf-8")) & 0x7FFFFFFF
                jobs.append((k, rng_s, "crown", cand_params, hof_kind, hof_p, 40, True, False, "hof"))
                jobs.append((k, rng_s, "crown", cand_params, hof_kind, hof_p, 40, True, True, "hof"))
    return jobs


def load_hof_anchors() -> List[Tuple[str, str, Optional[Dict[str, float]]]]:
    g60 = dict(DEFAULT_CROWN_PARAMS)
    if GEN60_ANCHOR_FILE.exists():
        g60.update(json.loads(GEN60_ANCHOR_FILE.read_text("utf-8")))
    g63 = dict(DEFAULT_CROWN_PARAMS)
    if GEN63_ANCHOR_FILE.exists():
        g63.update(json.loads(GEN63_ANCHOR_FILE.read_text("utf-8")))
    elif BEST_PARAMS_FILE.exists():
        g63.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
    return [
        ("Vanilla", "vanilla", None),
        ("Gen60", "crown", g60),
        ("Gen63", "crown", g63),
    ]


def evaluate_league_metrics(rows: List[dict]) -> dict:
    """Compute PvE (70%), Self-Play Home/Away (20%), HoF Home/Away (10%), and 70/20/10 League Score."""
    mir_pve = summarize_results(rows, kind_filter="mirror", tag_filter="pve")
    chp_8c = summarize_results(rows, kind_filter="champ", tag_filter="pve")
    scg_8c = summarize_results(rows, kind_filter="scourge", tag_filter="pve")
    chp_6c = summarize_results(rows, kind_filter="champ", camps_subset=CORE_6_CAMPS, tag_filter="pve")
    scg_6c = summarize_results(rows, kind_filter="scourge", camps_subset=CORE_6_CAMPS, tag_filter="pve")
    mir_2c = summarize_results(rows, kind_filter="mirror", camps_subset=("Noble17", "Nomad20"), tag_filter="pve")

    gm_pve = mir_gate_score(mir_pve)
    gc_8c = undead_gate_score(chp_8c)
    gs_8c = undead_gate_score(scg_8c)
    gc_6c = undead_gate_score(chp_6c)
    gs_6c = undead_gate_score(scg_6c)

    pve_score = 0.24 * gm_pve + 0.38 * gc_8c + 0.38 * gs_8c
    core6_obj = (mir_gate_score(mir_2c) + gc_6c + gs_6c) / 3.0

    sp_sum = summarize_results(rows, kind_filter="mirror", tag_filter="sp")
    hof_sum = summarize_results(rows, kind_filter="mirror", tag_filter="hof")
    sp_score = selfplay_gate_score(sp_sum) if sp_sum["n"] > 0 else pve_score
    hof_score = selfplay_gate_score(hof_sum) if hof_sum["n"] > 0 else pve_score

    league_score = 0.70 * pve_score + 0.20 * sp_score + 0.10 * hof_score
    return {
        "league_score": league_score,
        "pve_score": pve_score,
        "core6_obj": core6_obj,
        "sp_score": sp_score,
        "hof_score": hof_score,
        "gm_pve": gm_pve,
        "gc_8c": gc_8c,
        "gs_8c": gs_8c,
        "gc_6c": gc_6c,
        "gs_6c": gs_6c,
        "mir_pve": mir_pve,
        "chp_8c": chp_8c,
        "scg_8c": scg_8c,
        "chp_6c": chp_6c,
        "scg_6c": scg_6c,
        "sp": sp_sum,
        "hof": hof_sum,
    }


def league_pareto_check(cand_m: dict, ref_m: dict) -> Tuple[float, bool]:
    """Strict Gen 64 Pareto check across 70% PvE (8-Camp + Core-6C + 3-Mirror), 20% Self-Play (>=50% vs Best), and 10% HoF."""
    d_league = cand_m["league_score"] - ref_m["league_score"]
    d_pve = cand_m["pve_score"] - ref_m["pve_score"]
    dm_pve = cand_m["gm_pve"] - ref_m["gm_pve"]
    dc_8c = cand_m["gc_8c"] - ref_m["gc_8c"]
    ds_8c = cand_m["gs_8c"] - ref_m["gs_8c"]
    dc_6c = cand_m["gc_6c"] - ref_m["gc_6c"]
    ds_6c = cand_m["gs_6c"] - ref_m["gs_6c"]
    d_sp = cand_m["sp_score"] - ref_m["sp_score"]
    d_hof = cand_m["hof_score"] - ref_m["hof_score"]
    sp_wr_ok = (cand_m["sp"]["n"] == 0) or (cand_m["sp"]["win_rate"] >= 0.500 - 1e-6)

    ok = (
        d_league > 0.0
        and d_pve >= -0.20
        and dm_pve >= -0.80
        and dc_8c >= -0.50
        and ds_8c >= -0.50
        and dc_6c >= -0.60
        and ds_6c >= -0.60
        and d_sp >= -0.35
        and d_hof >= -0.55
        and sp_wr_ok
    )
    return d_league, ok


def multi_camp_breakdown_str(rows: List[dict]) -> str:
    pve_rows = [r for r in rows if r.get("league_tag", "pve") == "pve"]
    lines = []
    m_parts = []
    for mc in MIRROR_3_CAMPS:
        mg = summarize_results(pve_rows, kind_filter="mirror", camp_filter=mc)
        if mg["n"] > 0:
            m_parts.append(f"{mc[:3]}={mg['win_rate']*100:5.1f}%(Alv={mg['p_alive']:.1f}v{mg['e_alive']:.1f},R={mg['rounds']:.1f})")
    if m_parts:
        lines.append("  Mir3C(PvE): " + " | ".join(m_parts))

    for k_lbl, k_id in (("Chp8C", "champ"), ("Scg8C", "scourge")):
        all_g = summarize_results(pve_rows, kind_filter=k_id)
        if all_g["n"] == 0:
            continue
        c6_g = summarize_results(pve_rows, kind_filter=k_id, camps_subset=CORE_6_CAMPS)
        parts = []
        for c in ALL_8_CAMPS:
            cg = summarize_results(pve_rows, kind_filter=k_id, camp_filter=c)
            if cg["n"] > 0:
                parts.append(f"{c[:3]}={cg['win_rate']*100:4.0f}%(K{cg['e_killed']:.1f})")
        lines.append(
            f"  {k_lbl}[{all_g['n']}]: W={all_g['win_rate']*100:5.1f}%(6C={c6_g['win_rate']*100:4.1f}%) "
            f"K={all_g['e_killed']:.1f} CD={all_g['core_dead']:.2f} Chf={all_g['chief_rate']*100:3.0f}% "
            f"R={all_g['rounds']:.1f} Pt={all_g['p_time']:.2f} | " + " ".join(parts)
        )
    return "\n".join(lines)


def print_league_summary(label: str, m: dict, elapsed: float = 0.0, ref_m: Optional[dict] = None, rows: Optional[List[dict]] = None):
    hdr = (
        f"{label:<24} | League={m['league_score']:6.2f} "
        f"[PvE70={m['pve_score']:5.1f}(6C={m['core6_obj']:5.1f}) "
        f"SP20={m['sp_score']:5.1f}(W={m['sp']['win_rate']*100:5.1f}%,k={m['sp']['standoff_k']:.2f}) "
        f"HoF10={m['hof_score']:5.1f}(W={m['hof']['win_rate']*100:5.1f}%)]"
    )
    if ref_m is not None:
        dl, ok = league_pareto_check(m, ref_m)
        ptag = "PARETO_OK" if ok else "PARETO_FAIL"
        hdr += (
            f" | dL={dl:+5.2f} (dPvE={m['pve_score']-ref_m['pve_score']:+4.2f} "
            f"dC={m['gc_8c']-ref_m['gc_8c']:+4.2f} dS={m['gs_8c']-ref_m['gs_8c']:+4.2f} "
            f"dSP={m['sp_score']-ref_m['sp_score']:+4.2f} dHoF={m['hof_score']-ref_m['hof_score']:+4.2f}) {ptag}"
        )
    out = f"{hdr} ({elapsed:.2f}s)"
    if rows is not None:
        extra = multi_camp_breakdown_str(rows)
        if extra:
            out += f"\n{extra}"
    print(out, flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["symmetry", "eval", "league", "ablate", "optimize"], default="league")
    ap.add_argument("--rollouts", type=int, default=8)
    ap.add_argument("--iters", type=int, default=20)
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

    hof_anchors = load_hof_anchors()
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
        list(pool.map(_run_single_job, [(all_keys[0], i + 1, "vanilla", None, "vanilla", None, 2, False, False, "pve") for i in range(args.workers)]))
        print(f"Workers & Numba LLVM JIT warmed up in {time.perf_counter() - t_pool:.2f}s.", flush=True)

        if args.mode == "symmetry":
            params = dict(DEFAULT_CROWN_PARAMS)
            if BEST_PARAMS_FILE.exists():
                params.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
            t0 = time.perf_counter()
            sp_jobs: List[JobSpec] = []
            for k in mirror_all:
                for r in range(args.rollouts):
                    rng_s = zlib.crc32(f"sym:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
                    sp_jobs.append((k, rng_s, "crown", params, "crown", params, 40, True, False, "sp"))
                    sp_jobs.append((k, rng_s, "crown", params, "crown", params, 40, True, True, "sp"))
            rows = list(pool.map(_run_single_job, sp_jobs, chunksize=4))
            dt = time.perf_counter() - t0
            sp = summarize_results(rows, kind_filter="mirror", tag_filter="sp")
            print(
                f"Crown Best vs Crown Best (Home+Away Self-Play, n={sp['n']}) | "
                f"W={sp['win_rate']*100:6.2f}% Alv={sp['p_alive']:.3f}v{sp['e_alive']:.3f} "
                f"Vital={sp['p_vital_frac']*100:5.2f}%v{sp['e_vital_frac']*100:5.2f}% "
                f"R={sp['rounds']:.2f} k_standoff={sp['standoff_k']:.2f} TO={sp['timeout_rate']*100:.1f}% ({dt:.2f}s)"
            )
            for mc in MIRROR_3_CAMPS:
                smc = summarize_results(rows, kind_filter="mirror", camp_filter=mc, tag_filter="sp")
                print(
                    f"  [{mc:<11} n={smc['n']:3d}] W={smc['win_rate']*100:6.2f}% "
                    f"Alv={smc['p_alive']:.2f}v{smc['e_alive']:.2f} R={smc['rounds']:.2f} k={smc['standoff_k']:.2f}"
                )

        elif args.mode in ("eval", "league"):
            anchor_p = dict(DEFAULT_CROWN_PARAMS)
            if GEN63_ANCHOR_FILE.exists():
                anchor_p.update(json.loads(GEN63_ANCHOR_FILE.read_text("utf-8")))
            for k64 in ("g64_ancient_pike_ce_breach", "g64_nomad_sand_net_lock", "g64_anti_adrenaline_sync"):
                anchor_p[k64] = 0.0
            params = dict(DEFAULT_CROWN_PARAMS)
            if BEST_PARAMS_FILE.exists():
                params.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
            params.update(
                {
                    "g64_ancient_pike_ce_breach": DEFAULT_CROWN_PARAMS["g64_ancient_pike_ce_breach"],
                    "g64_ancient_unshield_mult": DEFAULT_CROWN_PARAMS["g64_ancient_unshield_mult"],
                    "g64_nomad_sand_net_lock": DEFAULT_CROWN_PARAMS["g64_nomad_sand_net_lock"],
                    "g64_anti_adrenaline_sync": DEFAULT_CROWN_PARAMS["g64_anti_adrenaline_sync"],
                }
            )
            for split_lbl, keys, seed_off in [
                ("TRAIN (606..1010)", train_keys, 0),
                ("HOLDOUT (101..505)", test_keys, 777),
            ]:
                print(f"\n--- {split_lbl} ---", flush=True)
                t0 = time.perf_counter()
                r_anc = list(pool.map(_run_single_job, build_mixed_league_jobs(keys, args.rollouts, anchor_p, anchor_p, hof_anchors, base_seed_offset=seed_off), chunksize=4))
                m_anc = evaluate_league_metrics(r_anc)
                print_league_summary("Gen63 Anchor", m_anc, time.perf_counter() - t0, rows=r_anc)

                t0 = time.perf_counter()
                r_g64 = list(pool.map(_run_single_job, build_mixed_league_jobs(keys, args.rollouts, params, anchor_p, hof_anchors, base_seed_offset=seed_off), chunksize=4))
                m_g64 = evaluate_league_metrics(r_g64)
                print_league_summary("Gen64 Champion", m_g64, time.perf_counter() - t0, ref_m=m_anc, rows=r_g64)

        elif args.mode == "ablate":
            base_p = dict(DEFAULT_CROWN_PARAMS)
            if GEN63_ANCHOR_FILE.exists():
                base_p.update(json.loads(GEN63_ANCHOR_FILE.read_text("utf-8")))
            elif BEST_PARAMS_FILE.exists():
                base_p.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
            for k64 in (
                "g64_ancient_pike_ce_breach",
                "g64_nomad_sand_net_lock",
                "g64_anti_adrenaline_sync",
            ):
                base_p[k64] = 0.0

            for split_lbl, split_keys in [("TRAIN (606..1010)", train_keys), ("HOLDOUT (101..505)", test_keys)]:
                print(f"\n=== MIXED LEAGUE ABLATION: {split_lbl} ===", flush=True)
                t0 = time.perf_counter()
                ref_jobs = build_mixed_league_jobs(split_keys, args.rollouts, base_p, base_p, hof_anchors)
                ref_rows = list(pool.map(_run_single_job, ref_jobs, chunksize=4))
                ref_m = evaluate_league_metrics(ref_rows)
                print_league_summary("0.Gen63_Anchor", ref_m, time.perf_counter() - t0, rows=ref_rows)

                ablations = [
                    ("1.+Ancient_CE_Breach", {**base_p, "g64_ancient_pike_ce_breach": 1.0}),
                    ("2.+Nomad_Sand_Net", {**base_p, "g64_nomad_sand_net_lock": 1.0}),
                    ("3.+Anti_Adren_Sync", {**base_p, "g64_anti_adrenaline_sync": 1.0}),
                    (
                        "4.ALL_G64_COMBINED",
                        {
                            **base_p,
                            "g64_ancient_pike_ce_breach": 1.0,
                            "g64_nomad_sand_net_lock": 1.0,
                            "g64_anti_adrenaline_sync": 1.0,
                        },
                    ),
                ]
                for name, p_mod in ablations:
                    t0 = time.perf_counter()
                    jobs = build_mixed_league_jobs(split_keys, args.rollouts, p_mod, base_p, hof_anchors)
                    rows = list(pool.map(_run_single_job, jobs, chunksize=4))
                    m = evaluate_league_metrics(rows)
                    print_league_summary(name, m, time.perf_counter() - t0, ref_m=ref_m, rows=rows)

        elif args.mode == "optimize":
            rng = random.Random(20261130)
            anchor_p = dict(DEFAULT_CROWN_PARAMS)
            if GEN63_ANCHOR_FILE.exists():
                anchor_p.update(json.loads(GEN63_ANCHOR_FILE.read_text("utf-8")))
            elif BEST_PARAMS_FILE.exists():
                anchor_p.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
            for k64 in ("g64_ancient_pike_ce_breach", "g64_nomad_sand_net_lock", "g64_anti_adrenaline_sync"):
                anchor_p[k64] = 0.0

            best_p = dict(DEFAULT_CROWN_PARAMS)
            if BEST_PARAMS_FILE.exists():
                best_p.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
            best_p.update({
                "g64_ancient_pike_ce_breach": 1.0,
                "g64_nomad_sand_net_lock": 1.0,
                "g64_anti_adrenaline_sync": 1.0,
            })

            print("\n=== Gen 64 Mixed League Evolution (70% PvE / 20% Self-Play / 10% HoF) ===", flush=True)
            t0 = time.perf_counter()
            anc_tr_rows = list(pool.map(_run_single_job, build_mixed_league_jobs(train_keys, args.rollouts, anchor_p, anchor_p, hof_anchors), chunksize=4))
            anc_tr_m = evaluate_league_metrics(anc_tr_rows)
            print_league_summary("Gen63 Anchor [Train]", anc_tr_m, time.perf_counter() - t0, rows=anc_tr_rows)

            t0 = time.perf_counter()
            best_tr_rows = list(pool.map(_run_single_job, build_mixed_league_jobs(train_keys, args.rollouts, best_p, best_p, hof_anchors), chunksize=4))
            best_tr_m = evaluate_league_metrics(best_tr_rows)
            # Also evaluate best_p against anchor_p on BOTH Train and Holdout so we see direct head-to-head gain!
            vs_anc_rows = list(pool.map(_run_single_job, build_mixed_league_jobs(train_keys, args.rollouts, best_p, anchor_p, hof_anchors), chunksize=4))
            vs_anc_m = evaluate_league_metrics(vs_anc_rows)
            print_league_summary("Init G64 vs Gen63 [Tr]", vs_anc_m, time.perf_counter() - t0, ref_m=anc_tr_m, rows=vs_anc_rows)

            t0 = time.perf_counter()
            ho_anc_rows0 = list(pool.map(_run_single_job, build_mixed_league_jobs(test_keys, args.rollouts, anchor_p, anchor_p, hof_anchors, base_seed_offset=777), chunksize=4))
            ho_anc_m0 = evaluate_league_metrics(ho_anc_rows0)
            print_league_summary("Gen63 Anchor [Holdout]", ho_anc_m0, time.perf_counter() - t0, rows=ho_anc_rows0)
            t0 = time.perf_counter()
            ho_init_rows = list(pool.map(_run_single_job, build_mixed_league_jobs(test_keys, args.rollouts, best_p, anchor_p, hof_anchors, base_seed_offset=777), chunksize=4))
            ho_init_m = evaluate_league_metrics(ho_init_rows)
            print_league_summary("Init G64 vs Gen63 [Ho]", ho_init_m, time.perf_counter() - t0, ref_m=ho_anc_m0, rows=ho_init_rows)

            tunable_bounds = {
                "tank_shieldwall_deprio": (0.45, 0.72),
                "sw_ev_threshold": (0.95, 1.35),
                "polearm_step_hit_bonus": (1.10, 1.38),
                "flank_dps_mult": (1.50, 2.15),
                "cap_focus_weight": (0.25, 0.55),
                "cascade_kill_bonus": (1.30, 1.65),
                "rollout_gamma": (0.46, 0.58),
                "squire_mult": (0.30, 0.48),
                "g64_ancient_unshield_mult": (1.12, 1.34),
            }

            for it in range(1, args.iters + 1):
                cand_p = dict(best_p)
                sigma = 0.18 * (0.94 ** it)
                keys_to_mutate = rng.sample(list(tunable_bounds.keys()), k=rng.randint(2, 3))
                for mk in keys_to_mutate:
                    lo, hi = tunable_bounds[mk]
                    span = hi - lo
                    base_val = cand_p.get(mk, (lo + hi) * 0.5)
                    cand_p[mk] = round(min(hi, max(lo, base_val + rng.gauss(0.0, span * sigma))), 4)

                t0 = time.perf_counter()
                # Evaluate candidate against CURRENT BEST in the 20% Self-Play layer!
                cand_vs_best_rows = list(pool.map(_run_single_job, build_mixed_league_jobs(train_keys, args.rollouts, cand_p, best_p, hof_anchors), chunksize=4))
                cand_m = evaluate_league_metrics(cand_vs_best_rows)
                dt = time.perf_counter() - t0

                # Reference baseline when Best plays against Best (`sp_win_rate == 50.0%`)
                dl_step, ok_vs_best = league_pareto_check(cand_m, best_tr_m)
                _, ok_vs_anc = league_pareto_check(cand_m, anc_tr_m)

                if ok_vs_best and ok_vs_anc and dl_step > 0.10:
                    # Verify out-of-sample Holdout non-regression before promoting New Best!
                    ho_cand_rows = list(pool.map(_run_single_job, build_mixed_league_jobs(test_keys, args.rollouts, cand_p, anchor_p, hof_anchors, base_seed_offset=777), chunksize=4))
                    ho_cand_m = evaluate_league_metrics(ho_cand_rows)
                    _, ok_ho = league_pareto_check(ho_cand_m, ho_anc_m0)
                    if ok_ho:
                        best_p = cand_p
                        # Re-baseline `best_tr_m` with `best_p` vs `best_p` (`50%` SP baseline for next generation!)
                        best_tr_rows = list(pool.map(_run_single_job, build_mixed_league_jobs(train_keys, args.rollouts, best_p, best_p, hof_anchors), chunksize=4))
                        best_tr_m = evaluate_league_metrics(best_tr_rows)
                        BEST_PARAMS_FILE.write_text(json.dumps(best_p, indent=2), encoding="utf-8")
                        print_league_summary(f"Iter {it:02d} *PROMOTED*", cand_m, dt, ref_m=anc_tr_m, rows=cand_vs_best_rows)
                        print_league_summary(f"  -> Holdout Check", ho_cand_m, 0.0, ref_m=ho_anc_m0)
                        continue
                if it % 4 == 0:
                    print_league_summary(f"Iter {it:02d} (cand)", cand_m, dt, ref_m=best_tr_m)

            BEST_PARAMS_FILE.write_text(json.dumps(best_p, indent=2), encoding="utf-8")
            print("\n=== Final Dual-Set Gate (Gen 64 Tuned vs Gen 63 Anchor, 2x Rollouts) ===", flush=True)
            for split_lbl, split_keys, seed_off in [
                ("TRAIN (606..1010)", train_keys, 0),
                ("HOLDOUT (101..505)", test_keys, 777),
            ]:
                print(f"\n--- {split_lbl} ---", flush=True)
                t0 = time.perf_counter()
                r_anc = list(pool.map(_run_single_job, build_mixed_league_jobs(split_keys, args.rollouts * 2, anchor_p, anchor_p, hof_anchors, base_seed_offset=seed_off), chunksize=4))
                m_anc = evaluate_league_metrics(r_anc)
                print_league_summary("Gen63 Anchor", m_anc, time.perf_counter() - t0, rows=r_anc)

                t0 = time.perf_counter()
                r_g64 = list(pool.map(_run_single_job, build_mixed_league_jobs(split_keys, args.rollouts * 2, best_p, anchor_p, hof_anchors, base_seed_offset=seed_off), chunksize=4))
                m_g64 = evaluate_league_metrics(r_g64)
                print_league_summary("Gen64 Champion", m_g64, time.perf_counter() - t0, ref_m=m_anc, rows=r_g64)


if __name__ == "__main__":
    main()
