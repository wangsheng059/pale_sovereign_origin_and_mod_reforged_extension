"""Phase B.3 Hard-Gate Benchmark: Paired CRN Evaluation of OfflineCRNSearchPolicy vs Frozen Gen 75.

Compares `OfflineCRNSearchPolicy` against frozen `Gen 75` on identical `(snap_key, rng_seed)` battles
across:
  - `hard`: Track A Train `Nomad20` + `Necro19` (Champ & Scourge)
  - `three_track_train`: Track A (v3 Train) + Track B (player1_v2 Train) + Track C (early_v1 Train)
  - `three_track_holdout`: Track A (v3 Holdout) + Track B (player1_v2 Holdout) + Track C (early_v1 Holdout)

Also prints paired win-flip statistics (`G75_L->Search_W` vs `G75_W->Search_L`), paired t-stat,
and the Top-20 largest-ΔQ divergence legality audit table.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import math
import pathlib
import sys
import time
import zlib
from collections import Counter, defaultdict
from typing import Dict, List, Optional, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.cli_bench import (
    filter_formal_schedule_keys,
    load_gen75_anchor,
    summarize_results,
    undead_gate_score,
)
from tools.headless_bb.crn_search import OfflineCRNSearchPolicy
from tools.headless_bb.engine import HeadlessBattle


DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
_W_SNAPS: Dict[str, dict] = {}
_W_G75_PARAMS: Dict[str, float] = {}


def _init_worker(snaps_bundle: Dict[str, dict], g75_params: Dict[str, float]):
    global _W_SNAPS, _W_G75_PARAMS
    _W_SNAPS = snaps_bundle
    _W_G75_PARAMS = g75_params


def _run_paired_job(job: tuple) -> dict:
    track, snap_key, rng_seed, max_rounds, search_cfg = job
    snap = _W_SNAPS[snap_key]

    t0 = time.perf_counter()
    p_base = CrownJewelsAutopilotPolicy(_W_G75_PARAMS)
    e_base = VanillaReforgedPolicy()
    res_base = HeadlessBattle(snap, rng_seed=rng_seed).run_battle(p_base, e_base, max_rounds=max_rounds)
    dt_base = time.perf_counter() - t0

    t1 = time.perf_counter()
    p_srch = OfflineCRNSearchPolicy(
        _W_G75_PARAMS,
        n_fast=search_cfg["n_fast"],
        n_full=search_cfg["n_full"],
        horizon_rounds=search_cfg["horizon_rounds"],
        max_candidates=search_cfg["max_cands"],
        accept_margin=search_cfg["accept_margin"],
        l1_promote_margin=search_cfg.get("l1_promote_margin", 0.5),
        search_max_round=search_cfg["search_max_round"],
        log_divergences=True,
        enemy_rollout_is_crown=False,
    )
    e_srch = VanillaReforgedPolicy()
    res_srch = HeadlessBattle(snap, rng_seed=rng_seed).run_battle(p_srch, e_srch, max_rounds=max_rounds)
    dt_srch = time.perf_counter() - t1

    return {
        "track": track,
        "snap_key": snap_key,
        "seed": rng_seed,
        "base": res_base,
        "srch": res_srch,
        "dt_base": dt_base,
        "dt_srch": dt_srch,
        "search_nodes": p_srch.search_nodes,
        "divergences_taken": p_srch.divergences_taken,
        "divergence_log": p_srch.divergence_log,
    }


def _load_track_splits():
    test_seeds = {"101", "202", "303", "404", "505"}
    train_seeds = {"606", "707", "808", "909", "1010"}

    def _load(fname: str, prefix: str, formal_pve_only: bool = False):
        raw = json.loads((DATA_DIR / fname).read_text("utf-8"))["snapshots"]
        keys = sorted(raw.keys())
        if formal_pve_only:
            keys = [k for k in filter_formal_schedule_keys(keys, snapshots=raw, assert_complete=False) if not k.startswith("mirror_")]
        tr = [k for k in keys if any(f"_s{s}_" in k for s in train_seeds)]
        ho = [k for k in keys if any(f"_s{s}_" in k for s in test_seeds)]
        prefixed_snaps = {f"{prefix}::{k}": raw[k] for k in keys}
        return prefixed_snaps, [f"{prefix}::{k}" for k in tr], [f"{prefix}::{k}" for k in ho]

    sa, a_tr, a_ho = _load("snapshots_multi_v3.json", "A", formal_pve_only=True)
    sb, b_tr, b_ho = _load("snapshots_player1_v2.json", "B", formal_pve_only=False)
    sc, c_tr, c_ho = _load("snapshots_early_v1.json", "C", formal_pve_only=False)
    all_snaps = {}
    all_snaps.update(sa)
    all_snaps.update(sb)
    all_snaps.update(sc)
    return all_snaps, (a_tr, b_tr, c_tr), (a_ho, b_ho, c_ho)


def _paired_mcnemar_summary(pairs: List[dict], label: str):
    base_rows = [p["base"] for p in pairs]
    srch_rows = [p["srch"] for p in pairs]
    gb = summarize_results(base_rows)
    gs = summarize_results(srch_rows)
    sb = undead_gate_score(gb)
    ss = undead_gate_score(gs)

    flips_up = sum(1 for p in pairs if p["base"]["won"] < 0.5 and p["srch"]["won"] > 0.5)
    flips_dn = sum(1 for p in pairs if p["base"]["won"] > 0.5 and p["srch"]["won"] < 0.5)
    both_w = sum(1 for p in pairs if p["base"]["won"] > 0.5 and p["srch"]["won"] > 0.5)
    both_l = sum(1 for p in pairs if p["base"]["won"] < 0.5 and p["srch"]["won"] < 0.5)

    # Exact one-sided binomial / McNemar z-score on discordant pairs
    n_disc = flips_up + flips_dn
    z_mcn = ((flips_up - flips_dn) / math.sqrt(n_disc)) if n_disc > 0 else 0.0

    # Paired per-battle score delta (`win*100 - core_dead*12 + vital*15`)
    diffs = []
    for p in pairs:
        b, s = p["base"], p["srch"]
        vb = float(b["won"]) * 100.0 - float(b.get("core_dead", 0.0)) * 12.0 + float(b.get("p_vital_frac", 0.0)) * 15.0
        vs = float(s["won"]) * 100.0 - float(s.get("core_dead", 0.0)) * 12.0 + float(s.get("p_vital_frac", 0.0)) * 15.0
        diffs.append(vs - vb)
    mean_d = sum(diffs) / float(max(1, len(diffs)))
    var_d = sum((x - mean_d) ** 2 for x in diffs) / float(max(1, len(diffs) - 1)) if len(diffs) > 1 else 0.0
    t_stat = (mean_d / math.sqrt(var_d / len(diffs))) if var_d > 1e-12 else 0.0

    tot_nodes = sum(p["search_nodes"] for p in pairs)
    tot_divs = sum(p["divergences_taken"] for p in pairs)
    avg_ms_node = (sum(p["dt_srch"] for p in pairs) * 1000.0 / max(1, tot_nodes))

    print(
        f"[{label:<20} n={len(pairs):3d}] "
        f"Win: {gb['win_rate']*100:5.2f}% -> {gs['win_rate']*100:5.2f}% (dW={(gs['win_rate']-gb['win_rate'])*100:+5.2f}%) | "
        f"Score: {sb:6.2f} -> {ss:6.2f} ({ss-sb:+6.2f}) | "
        f"CD: {gb['core_dead']:.2f} -> {gs['core_dead']:.2f} | "
        f"Chf: {gb['chief_rate']*100:4.1f}%->{gs['chief_rate']*100:4.1f}% | "
        f"Vit: {gb['p_vital_frac']*100:4.1f}%->{gs['p_vital_frac']*100:4.1f}% | "
        f"Flips: +{flips_up}/-{flips_dn} (z={z_mcn:+.2f}, t={t_stat:+.2f}) | "
        f"Nodes={tot_nodes} Div={tot_divs} ({avg_ms_node:.1f}ms/node)",
        flush=True,
    )
    return {
        "n": len(pairs),
        "g75_win": gb["win_rate"],
        "srch_win": gs["win_rate"],
        "d_win": gs["win_rate"] - gb["win_rate"],
        "g75_score": sb,
        "srch_score": ss,
        "d_score": ss - sb,
        "g75_cd": gb["core_dead"],
        "srch_cd": gs["core_dead"],
        "flips_up": flips_up,
        "flips_dn": flips_dn,
        "z_mcnemar": z_mcn,
        "paired_t": t_stat,
        "both_w": both_w,
        "both_l": both_l,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--suite", choices=["hard", "three_track_train", "three_track_holdout", "track_d", "all"], default="hard")
    ap.add_argument("--rollouts", type=int, default=2)
    ap.add_argument("--n-fast", type=int, default=2)
    ap.add_argument("--n-full", type=int, default=2)
    ap.add_argument("--horizon-rounds", type=int, default=1)
    ap.add_argument("--max-cands", type=int, default=4)
    ap.add_argument("--accept-margin", type=float, default=3.5)
    ap.add_argument("--l1-promote-margin", type=float, default=0.5)
    ap.add_argument("--search-max-round", type=int, default=8)
    ap.add_argument("--workers", type=int, default=20)
    ap.add_argument("--out-json", type=str, default="")
    args = ap.parse_args()

    g75_params = load_gen75_anchor()
    all_snaps, (a_tr, b_tr, c_tr), (a_ho, b_ho, c_ho) = _load_track_splits()

    search_cfg = {
        "n_fast": args.n_fast,
        "n_full": args.n_full,
        "horizon_rounds": args.horizon_rounds,
        "max_cands": args.max_cands,
        "accept_margin": args.accept_margin,
        "l1_promote_margin": args.l1_promote_margin,
        "search_max_round": args.search_max_round,
    }

    jobs: List[tuple] = []
    if args.suite in ("hard", "all"):
        hard_keys = [k for k in a_tr if ("Nomad20" in k or "Necro19" in k)]
        for k in hard_keys:
            for r in range(args.rollouts):
                rs = zlib.crc32(f"phaseb_hard:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
                jobs.append(("HARD_TRAIN", k, rs, 32, search_cfg))

    if args.suite in ("three_track_train", "all"):
        for tr_name, keys in (("A_TRAIN", a_tr), ("B_TRAIN", b_tr), ("C_TRAIN", c_tr)):
            for k in keys:
                for r in range(args.rollouts):
                    rs = zlib.crc32(f"phaseb_3t_tr:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
                    jobs.append((tr_name, k, rs, 32, search_cfg))

    if args.suite in ("three_track_holdout", "all"):
        for tr_name, keys in (("A_HOLDOUT", a_ho), ("B_HOLDOUT", b_ho), ("C_HOLDOUT", c_ho)):
            for k in keys:
                for r in range(args.rollouts):
                    rs = zlib.crc32(f"phaseb_3t_ho:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
                    jobs.append((tr_name, k, rs, 32, search_cfg))

    if args.suite == "track_d":
        td_raw = json.loads((DATA_DIR / "snapshots_track_d.json").read_text("utf-8"))["snapshots"]
        for k, sn in sorted(td_raw.items()):
            pk = f"D::{k}"
            all_snaps[pk] = sn
            ax = sn.get("axis", "TRACK_D")
            for r in range(args.rollouts):
                rs = zlib.crc32(f"phasec_trackd:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
                jobs.append((ax, pk, rs, 32, search_cfg))

    # Filter snaps bundle to only needed keys to keep worker IPC light
    needed_keys = {j[1] for j in jobs}
    sub_snaps = {k: all_snaps[k] for k in needed_keys}

    print(
        f"Launching Phase B.3 Paired CRN Benchmark: suite={args.suite}, paired_battles={len(jobs)}, "
        f"workers={args.workers}, cfg={search_cfg}",
        flush=True,
    )
    t0 = time.perf_counter()
    results: List[dict] = []
    with concurrent.futures.ProcessPoolExecutor(
        max_workers=args.workers,
        initializer=_init_worker,
        initargs=(sub_snaps, g75_params),
    ) as pool:
        done_cnt = 0
        for res in pool.map(_run_paired_job, jobs, chunksize=1):
            results.append(res)
            done_cnt += 1
            if done_cnt % max(1, len(jobs) // 8) == 0 or done_cnt == len(jobs):
                print(f"  Progress: {done_cnt}/{len(jobs)} paired battles ({time.perf_counter()-t0:.1f}s)", flush=True)

    elapsed = time.perf_counter() - t0
    print(f"\n=== Phase B.3 Paired CRN Benchmark Complete ({elapsed:.1f}s) ===", flush=True)

    by_track: Dict[str, List[dict]] = defaultdict(list)
    for r in results:
        by_track[r["track"]].append(r)

    summary_out: Dict[str, dict] = {}
    for tr_name in sorted(by_track.keys()):
        summary_out[tr_name] = _paired_mcnemar_summary(by_track[tr_name], tr_name)
        if tr_name == "HARD_TRAIN":
            for sub_lbl in ("champ_Nomad20", "scourge_Nomad20", "champ_Necro19", "scourge_Necro19"):
                sub_p = [p for p in by_track[tr_name] if sub_lbl.lower() in p["snap_key"].lower()]
                if sub_p:
                    summary_out[sub_lbl] = _paired_mcnemar_summary(sub_p, f"  {sub_lbl}")
    if args.suite == "track_d" and results:
        summary_out["TRACK_D_ALL"] = _paired_mcnemar_summary(results, "TRACK_D_ALL")

    # Compute 3-track composite if all 3 tracks present
    for split_suf in ("TRAIN", "HOLDOUT"):
        ka, kb, kc = f"A_{split_suf}", f"B_{split_suf}", f"C_{split_suf}"
        if ka in summary_out and kb in summary_out and kc in summary_out:
            t3_b = 0.55 * summary_out[ka]["g75_score"] + 0.20 * summary_out[kb]["g75_score"] + 0.25 * summary_out[kc]["g75_score"]
            t3_s = 0.55 * summary_out[ka]["srch_score"] + 0.20 * summary_out[kb]["srch_score"] + 0.25 * summary_out[kc]["srch_score"]
            print(
                f"  >>> THREE-TRACK {split_suf} COMPOSITE: Gen75={t3_b:.2f} -> Search={t3_s:.2f} (d3T={t3_s-t3_b:+.2f})",
                flush=True,
            )
            summary_out[f"THREE_TRACK_{split_suf}"] = {"g75_t3": t3_b, "srch_t3": t3_s, "d3t": t3_s - t3_b}

    # Top-20 Divergence Legality Audit (strictly from improved/flipped battles first)
    all_divs = []
    kind_counter = Counter()
    for p in results:
        improved = (p["srch"]["won"] > p["base"]["won"]) or (
            p["srch"]["won"] == p["base"]["won"] and p["srch"].get("core_dead", 0) < p["base"].get("core_dead", 0)
        )
        for d in p["divergence_log"]:
            kind_counter[d["chosen_kind"]] += 1
            rec = dict(d)
            rec["track"] = p["track"]
            rec["battle_flip"] = f"{int(p['base']['won']>0.5)}->{int(p['srch']['won']>0.5)}"
            rec["improved"] = improved
            all_divs.append(rec)

    print(f"\nDivergence Action Distribution (total={len(all_divs)}): {dict(kind_counter.most_common())}", flush=True)
    improved_divs = [d for d in all_divs if d["improved"]]
    top20 = sorted(improved_divs if len(improved_divs) >= 20 else all_divs, key=lambda x: x["delta_q"], reverse=True)[:20]
    print(f"\n=== Top-{len(top20)} Largest-dQ Divergences (Legality Audit) ===", flush=True)
    for idx, d in enumerate(top20, 1):
        print(
            f"  #{idx:2d} [{d['track']} {d['snap']} s={d['seed']} R{d['round']} {d['battle_flip']}] "
            f"{d['actor_cls']}({d['actor_mh']}, HP={d['actor_hp_pct']}, Fat={d['actor_fat_pct']}) "
            f"-> {d['chosen_kind']}({d['skill_id']}, tgt={d['target_cls']}, dest={d['dest_tile']}) "
            f"dQ={d['delta_q']:+.2f} L2={d['l2_pair']}",
            flush=True,
        )

    if args.out_json:
        out_p = pathlib.Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(
            json.dumps({"summary": summary_out, "kind_dist": dict(kind_counter), "top20": top20, "elapsed_s": elapsed}, indent=2, default=int),
            encoding="utf-8",
        )
        print(f"Saved report JSON to {out_p}", flush=True)


if __name__ == "__main__":
    main()
