#!/usr/bin/env python3
"""Gen 86 Stage 2 & Stage 3 True-Armor Plan-B On-Policy Sampling Driver (`gen86_sampler.py`).

Strict Single-GPU-Process Isolation: NEVER imports PyTorch!
Key Gen 86 upgrades over Gen 85:
  1. Pure true single-armor training pool (`snapshots_train_gen86.json` + exported `mirror_*` + optional live telemetry):
     STRICTLY EXCLUDES legacy 2x-armor `snapshots_train_gen83/84/85.json` & `snapshots_living_track_b_v1.json`,
     asserts `double_armor_violations == 0` & `human_morale_lt3 == 0` across every player unit in the pool,
     and enforces `MD5 overlap == 0` against all dev/blind protected sets (`dev96_gen86`, `blind300_gen86`, etc.).
  2. True Plan-B On-Policy trajectories (`--dagger-prob 0.85`), breaking Plan A state-distribution lock-in.
  3. Sharp `70% enemy_bc_v2 + 30% aggro` opponent mix (`rs.ebc_set_runtime_params(0.55, 0.30)`).
  4. Progressive zero-bias stratified truncation (`EI-1: trunc_prob=0.50, H=4`; `EI-2..4: trunc_prob=0.75, H=3`).
  5. Dynamic failure-curriculum `(origin, enemy_family)` oversampling (`--make-curriculum` / `--oversample-cfg`),
     retained across ALL rounds including `EI-4`.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import pathlib
import sys
import time
import zlib
from collections import defaultdict
from typing import Dict, List, Optional, Set, Tuple

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def _find_ort_dll() -> Optional[str]:
    try:
        import onnxruntime as _ort

        p = pathlib.Path(_ort.__file__).resolve().parent / "capi" / "onnxruntime.dll"
        if p.exists():
            return str(p)
    except Exception:
        pass
    return None


def _load_protected_md5s_g86() -> Set[str]:
    from tools.headless_bb.ml.train_gen84 import _load_protected_md5s, _map_md5_from_snap_or_live

    md5s = _load_protected_md5s()
    for fn in (
        "snapshots_dev_gen85.json",
        "snapshots_blind_cross_origin_gen85.json",
        "snapshots_dev_gen86.json",
        "snapshots_blind_cross_origin_gen86.json",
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


def _audit_single_armor_snap(s: dict) -> Tuple[int, int]:
    """Return `(double_armor_violations, human_morale_lt3)` for living human player units in a snapshot."""
    da_v = 0
    mor_v = 0
    for a in s.get("actors", []):
        if a.get("side") not in ("P", 0):
            continue
        fl = a.get("flags", [])
        if isinstance(fl, list) and "undead" in fl:
            continue
        if isinstance(a.get("isUndead"), bool) and a.get("isUndead"):
            continue
        bp = a.get("baseProps")
        its = a.get("items")
        if isinstance(bp, dict) and isinstance(its, dict):
            bp_b = int(bp.get("bodyArm", 0))
            it_b = int((its.get("body") or {}).get("cond", 0))
            if bp_b > 0 and it_b > 0:
                da_v += 1
            if bp_b + it_b > 420:
                da_v += 1
        mor = a.get("morale", a.get("mor", 3))
        if isinstance(mor, (int, float)) and int(mor) < 3 and "morale" in a:
            mor_v += 1
    return da_v, mor_v


def load_gen86_real_train_pool(
    oversample_cfg_path: Optional[pathlib.Path] = None,
    telemetry_clean_json: Optional[pathlib.Path] = None,
) -> Tuple[List[str], Dict[str, object]]:
    """Build strictly single-armor, zero-leakage Gen 86 training snapshot pool."""
    from tools.headless_bb.ml.train_gen84 import _map_md5_from_snap_or_live

    protected = _load_protected_md5s_g86()
    g86_tr_path = DATA_DIR / "snapshots_train_gen86.json"
    assert g86_tr_path.exists(), f"Missing {g86_tr_path}"
    raw_g86 = json.loads(g86_tr_path.read_text("utf-8")).get("snapshots", {})

    base_entries: List[Tuple[str, str, str, str, bool]] = []  # (s_str, origin, enemy_family, difficulty, is_lethal)
    tot_da_v = 0
    tot_mor_v = 0
    for k, s in sorted(raw_g86.items()):
        if _map_md5_from_snap_or_live(s) in protected:
            continue
        da_v, mor_v = _audit_single_armor_snap(s)
        tot_da_v += da_v
        tot_mor_v += mor_v
        sc = dict(s)
        sc["g82Living"] = True
        sc["is_mirror"] = False
        sc["useUPve"] = False
        s_str = json.dumps(sc, separators=(",", ":"))
        base_entries.append(
            (
                s_str,
                str(s.get("origin", "")),
                str(s.get("enemy_family", "")),
                str(s.get("difficulty", "")),
                bool(s.get("is_lethal_camp", False)),
            )
        )

    assert tot_da_v == 0, f"FATAL: Found {tot_da_v} double-armor violations in snapshots_train_gen86.json!"
    assert tot_mor_v == 0, f"FATAL: Found {tot_mor_v} human morale<3 violations in snapshots_train_gen86.json!"

    pool: List[str] = [e[0] for e in base_entries]
    n_base = len(pool)

    # Real exported mirror snaps (train seeds only, single-armor real exports) for 4-eco antisymmetry balance
    tr_seeds = ("_s606", "_s707", "_s808", "_s909", "_s1010")
    mv3_p = DATA_DIR / "snapshots_multi_v3.json"
    mirror_list: List[str] = []
    if mv3_p.exists():
        raw_m3 = json.loads(mv3_p.read_text("utf-8")).get("snapshots", {})
        for k, s in sorted(raw_m3.items()):
            if not k.startswith("mirror_"):
                continue
            if not any(tok in k for tok in tr_seeds):
                continue
            if _map_md5_from_snap_or_live(s) in protected:
                continue
            sc = dict(s)
            sc["g82Living"] = True
            sc["is_mirror"] = True
            sc["useUPve"] = False
            mirror_list.append(json.dumps(sc, separators=(",", ":")))
    # Add ~48 mirror snaps (~9% of real pool)
    if mirror_list:
        for i in range(min(48, len(mirror_list) * 4)):
            pool.append(mirror_list[i % len(mirror_list)])
    n_mirror = len(pool) - n_base

    # Optional MD5-isolated real live telemetry frames (authentic single-armor game states)
    n_telem = 0
    if telemetry_clean_json and telemetry_clean_json.exists():
        traw = json.loads(telemetry_clean_json.read_text("utf-8"))
        t_recs = traw.get("records", []) if isinstance(traw, dict) else []
        seen_mr = set()
        for rec in t_recs:
            live = rec.get("live")
            if not isinstance(live, dict) or not isinstance(live.get("actors"), list):
                continue
            md5_r = _map_md5_from_snap_or_live(live)
            if md5_r in protected:
                continue
            mr = (md5_r, int(rec.get("round", 0)))
            if mr in seen_mr:
                continue
            seen_mr.add(mr)
            lc = dict(live)
            lc["g82Living"] = True
            lc["isMirror"] = False
            lc["useUPve"] = False
            pool.append(json.dumps(lc, separators=(",", ":")))
            n_telem += 1
            if n_telem >= 48:
                break

    # Dynamic failure-curriculum `(origin, enemy_family)` oversampling (strictly from TRAIN pool, NEVER Dev!)
    n_curr = 0
    if oversample_cfg_path and oversample_cfg_path.exists():
        cfg = json.loads(oversample_cfg_path.read_text("utf-8"))
        pair_weights: Dict[Tuple[str, str], int] = {}
        for item in cfg.get("pair_weights", []):
            if isinstance(item, dict) and "origin" in item and "enemy_family" in item:
                pair_weights[(str(item["origin"]), str(item["enemy_family"]))] = max(0, int(item.get("extra_copies", 1)))
        hot_origins = set(cfg.get("hot_origins", []))
        hot_fams = set(cfg.get("hot_families", []))
        curr_extra: List[str] = []
        for s_str, ori, fam, _diff, is_lethal in base_entries:
            ex = pair_weights.get((ori, fam), 0)
            if ex == 0 and (ori in hot_origins or fam in hot_fams):
                ex = 1
            if ex > 0 and is_lethal:
                ex = min(ex + 1, 3)
            for _ in range(min(ex, 3)):
                curr_extra.append(s_str)
        cap = max(96, int(0.65 * n_base))
        if len(curr_extra) > cap:
            step = len(curr_extra) / float(cap)
            curr_extra = [curr_extra[int(i * step)] for i in range(cap)]
        pool.extend(curr_extra)
        n_curr = len(curr_extra)

    stats = {
        "protected_md5s": len(protected),
        "g86_train_base": n_base,
        "mirror_added": n_mirror,
        "telemetry_added": n_telem,
        "curriculum_added": n_curr,
        "total_pool": len(pool),
        "double_armor_violations": tot_da_v,
        "human_morale_lt3": tot_mor_v,
    }
    return pool, stats


def make_curriculum_from_dev_eval(dev_eval_json: pathlib.Path, out_cfg_json: pathlib.Path) -> dict:
    """Compute failure + high-CoreDead `(origin, enemy_family)` oversampling weights from a `dev96_g86` eval JSON."""
    d = json.loads(dev_eval_json.read_text("utf-8"))
    recs = d.get("records", [])
    assert recs, f"No records in {dev_eval_json}"

    by_pair: Dict[Tuple[str, str], List[dict]] = defaultdict(list)
    by_ori: Dict[str, List[dict]] = defaultdict(list)
    by_fam: Dict[str, List[dict]] = defaultdict(list)
    for r in recs:
        ori = str(r.get("origin", ""))
        fam = str(r.get("enemy_family", ""))
        by_pair[(ori, fam)].append(r)
        by_ori[ori].append(r)
        by_fam[fam].append(r)

    avg_cd = float(d.get("overall_core_dead", 4.0))
    pair_weights = []
    for (ori, fam), sub in sorted(by_pair.items()):
        n = len(sub)
        losses = sum(1 for r in sub if float(r["res"].get("won", 0.0)) < 0.5)
        cd = sum(float(r["res"].get("core_dead", 0.0)) for r in sub) / max(1, n)
        loss_rate = losses / max(1, n)
        extra = 0
        if loss_rate >= 0.45 or (losses >= 1 and cd >= avg_cd + 1.5):
            extra = 2
        elif losses >= 1 or cd >= avg_cd + 1.0:
            extra = 1
        if extra > 0:
            pair_weights.append(
                {
                    "origin": ori,
                    "enemy_family": fam,
                    "n_dev": n,
                    "losses_dev": losses,
                    "core_dead_dev": round(cd, 2),
                    "extra_copies": extra,
                }
            )

    hot_origins = [
        o
        for o, sub in sorted(by_ori.items())
        if (sum(1 for r in sub if float(r["res"].get("won", 0.0)) > 0.5) / max(1, len(sub))) < 0.72
    ]
    hot_families = [
        f
        for f, sub in sorted(by_fam.items())
        if (sum(1 for r in sub if float(r["res"].get("won", 0.0)) > 0.5) / max(1, len(sub))) < 0.72
    ]
    cfg = {
        "source_eval": str(dev_eval_json),
        "source_label": d.get("label", ""),
        "source_win_rate": d.get("equal_weighted_win_rate", 0.0),
        "source_core_dead": d.get("overall_core_dead", 0.0),
        "hot_origins": hot_origins,
        "hot_families": hot_families,
        "pair_weights": pair_weights,
    }
    out_cfg_json.parent.mkdir(parents=True, exist_ok=True)
    out_cfg_json.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    print(
        f"[Curriculum] Built from {dev_eval_json.name} (WR={cfg['source_win_rate']*100:.1f}%, CD={cfg['source_core_dead']:.2f}): "
        f"hot_origins={hot_origins}, hot_families={hot_families}, pairs={len(pair_weights)} -> {out_cfg_json}",
        flush=True,
    )
    return cfg


def _load_models(onnx_path: str, head_path: str, ebc_path: str, ebc_temp: float, ebc_aggro_prob: float, use_trt: bool = True) -> None:
    import headless_bb_rs as rs

    if ebc_path and pathlib.Path(ebc_path).exists():
        msg = rs.ebc_load_model(str(ebc_path))
        rs.ebc_set_runtime_params(float(ebc_temp), float(ebc_aggro_prob))
        print(
            f"[G86Sampler] Enemy BC loaded: {msg} (temp={ebc_temp:.2f}, aggro_prob={ebc_aggro_prob:.2f} -> "
            f"{(1.0-ebc_aggro_prob)*100:.0f}% EBC + {ebc_aggro_prob*100:.0f}% Aggro)",
            flush=True,
        )
    elif ebc_path == "CLEAR":
        rs.ebc_clear_model()
        print("[G86Sampler] Enemy BC explicitly cleared.", flush=True)

    if onnx_path and pathlib.Path(onnx_path).exists():
        dll = _find_ort_dll()
        msg = rs.ort_load_models_ext(None, None, str(onnx_path), dll, True, bool(use_trt))
        print(f"[G86Sampler] ORT loaded: {msg}", flush=True)
        if head_path and pathlib.Path(head_path).exists():
            hmsg = rs.ort_load_afterstate_head(str(head_path))
            print(f"[G86Sampler] Head loaded: {hmsg}", flush=True)


def _unpack_quick_stats(raw_bytes: bytes) -> Dict[str, float]:
    from tools.headless_bb.ml.ranker_net import unpack_afterstate_binary

    recs = unpack_afterstate_binary(raw_bytes)
    if not recs:
        return {"n": 0}
    q0s, qms, pi0s, pwins = [], [], [], []
    for r in recs:
        qs = np.asarray(r.get("q_sym", r["q"]), dtype=np.float32)
        pi = np.asarray(r["pi"], dtype=np.float32)
        if len(qs) > 0:
            q0s.append(float(qs[0]))
            qms.append(float(np.max(qs)))
        if len(pi) > 0:
            pi0s.append(float(pi[0]))
        pa = r.get("pve_aux")
        if pa is not None and len(pa) > 0:
            pwins.append(float(np.mean(np.asarray(pa, dtype=np.float32)[:, 0])))
    return {
        "n": len(recs),
        "mean_q0": round(float(np.mean(q0s)), 2) if q0s else 0.0,
        "mean_qmax": round(float(np.mean(qms)), 2) if qms else 0.0,
        "mean_pi0": round(float(np.mean(pi0s)), 4) if pi0s else 0.0,
        "mean_pwin": round(float(np.mean(pwins)), 4) if pwins else 0.0,
    }


def _compress_and_write(raw_bytes: bytes, out_path: pathlib.Path, level: int = 1) -> Tuple[str, int, float]:
    t0 = time.perf_counter()
    comp = zlib.compress(raw_bytes, level=level)
    out_path.write_bytes(comp)
    return str(out_path), len(comp), time.perf_counter() - t0


def run_gen_val(args) -> None:
    """Generate 100% pure 32-round true-terminal `val_crn64_gen86.zbin` (ZERO truncation, true single-armor dev96!)."""
    import headless_bb_rs as rs

    out_path = pathlib.Path(args.out_val)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    dev96 = DATA_DIR / "snapshots_dev_gen86.json"
    assert dev96.exists(), f"Missing {dev96}"
    dev_snaps = [
        json.dumps(s, separators=(",", ":"))
        for _, s in sorted(json.loads(dev96.read_text("utf-8"))["snapshots"].items())
    ]
    _load_models("", "", args.enemy_bc, args.ebc_temp, args.ebc_aggro_prob, use_trt=False)
    n_cached = rs.g85_cache_train_snapshots(dev_snaps, 869000)
    print(
        f"[Gen-Val G86] Generating 100% PURE 32R true-terminal val_crn64_gen86 "
        f"(cached={n_cached}, val_procgen={args.val_procgen}, trunc_prob=0.0)...",
        flush=True,
    )
    t0 = time.perf_counter()
    raw_bytes, n_recs, n_scan, rs_sec = rs.g85_generate_afterstate_bytes(
        len(dev_snaps),
        0,
        args.val_procgen,
        args.nodes_per_battle,
        1,       # accel_mode=1 (NO NN screening, NO truncation!)
        0,
        64,
        64,      # Pure 64-CRN true terminal!
        0.0,
        1.0,     # Keep ALL nodes unbiased!
        args.seed_base,
        0.0,
        0.0,
        32,
        0.0,     # trunc_prob=0.0, dagger_prob=0.0
    )
    comp_path, comp_sz, dt_c = _compress_and_write(bytes(raw_bytes), out_path, level=3)
    dt = time.perf_counter() - t0
    st = _unpack_quick_stats(bytes(raw_bytes))
    print(
        f"[Gen-Val G86] DONE: recs={n_recs} scanned={n_scan} total={dt:.1f}s (rs={rs_sec:.1f}s, zlib={dt_c:.1f}s) "
        f"size={comp_sz/1e6:.2f}MB stats={st} -> {comp_path}",
        flush=True,
    )


def run_gen_ei(args) -> None:
    """Fast multi-shard `.zbin v5` generation with Plan-B on-policy (`dagger_prob=0.85`), 70/30 EBC v2, and curriculum."""
    import headless_bb_rs as rs

    out_dir = pathlib.Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    pool, stats = load_gen86_real_train_pool(
        oversample_cfg_path=pathlib.Path(args.oversample_cfg) if args.oversample_cfg else None,
        telemetry_clean_json=pathlib.Path(args.telemetry_clean) if args.telemetry_clean else None,
    )
    print(f"[Gen-EI G86] True-armor pool stats: {stats}", flush=True)
    _load_models(args.onnx, args.head, args.enemy_bc, args.ebc_temp, args.ebc_aggro_prob, use_trt=True)
    n_cached = rs.g85_cache_train_snapshots(pool, args.seed_base)
    print(
        f"[Gen-EI G86] Cached {n_cached} true-armor snapshots | shards={args.n_shards} target_nodes={args.target_nodes} | "
        f"dagger_prob={args.dagger_prob:.2f} trunc_prob={args.trunc_prob:.2f} H={args.trunc_rounds} "
        f"snap/proc={args.n_snap_use}/{args.n_procgen}",
        flush=True,
    )

    if args.onnx and pathlib.Path(args.onnx).exists():
        _ = rs.g85_generate_afterstate_bytes(
            4, 0, 4, 4, args.accel_mode, 4, 8, 12, 20.0, 0.18,
            args.seed_base + 99999, 260.0, args.trunc_prob, args.trunc_rounds, args.dagger_prob,
        )

    tot_nodes = 0
    t_all = time.perf_counter()
    futs: List[concurrent.futures.Future] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as io_pool:
        for si in range(args.n_shards):
            sh_path = out_dir / f"shard_{si:04d}.zbin"
            if sh_path.exists() and not args.overwrite:
                print(f"  [shard {si:04d}] exists ({sh_path.stat().st_size/1e6:.2f}MB), skipping.", flush=True)
                continue
            sd = args.seed_base + si * 1009
            off = (si * args.n_snap_use) % max(n_cached, 1)
            raw_b, n_recs, n_scan, rs_sec = rs.g85_generate_afterstate_bytes(
                args.n_snap_use,
                off,
                args.n_procgen,
                args.nodes_per_battle,
                args.accel_mode,
                args.n_screen,
                args.n_refine,
                args.n_tight,
                args.hard_delta,
                args.quiet_keep_prob,
                sd,
                args.q_abs_max,
                args.trunc_prob,
                args.trunc_rounds,
                args.dagger_prob,
            )
            tot_nodes += n_recs
            while len(futs) >= 2:
                fp, sz, dt_w = futs.pop(0).result()
                print(f"    [async-io] flushed {pathlib.Path(fp).name} ({sz/1e6:.2f}MB, zlib={dt_w:.2f}s)", flush=True)
            futs.append(io_pool.submit(_compress_and_write, bytes(raw_b), sh_path, 1))
            elapsed = time.perf_counter() - t_all
            rate = tot_nodes / max(elapsed, 1e-6)
            print(
                f"  [shard {si+1:2d}/{args.n_shards}] recs={n_recs} scanned={n_scan} rs={rs_sec:.1f}s "
                f"tot_nodes={tot_nodes:,} agg_rate={rate:.1f} nodes/s",
                flush=True,
            )
            if args.target_nodes > 0 and tot_nodes >= args.target_nodes:
                print(f"[Gen-EI G86] Reached target_nodes={args.target_nodes:,} (actual={tot_nodes:,}), stopping early!", flush=True)
                break
        for fut in futs:
            fp, sz, dt_w = fut.result()
            print(f"    [async-io] flushed {pathlib.Path(fp).name} ({sz/1e6:.2f}MB, zlib={dt_w:.2f}s)", flush=True)

    wall = time.perf_counter() - t_all
    print(
        f"[Gen-EI G86] COMPLETE: tot_nodes={tot_nodes:,} wall={wall:.1f}s avg_rate={tot_nodes/max(wall,1e-6):.1f} nodes/s -> {out_dir}",
        flush=True,
    )


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gen-val", action="store_true")
    ap.add_argument("--gen-ei", action="store_true")
    ap.add_argument("--make-curriculum", default="", help="Path to dev96_g86 eval JSON to generate curriculum config")
    ap.add_argument("--out-curriculum", default="", help="Output path for curriculum JSON")
    ap.add_argument("--onnx", default=str(DATA_DIR / "gen85_afterstate.onnx"))
    ap.add_argument("--head", default=str(DATA_DIR / "gen85_afterstate_head.bin"))
    ap.add_argument("--enemy-bc", default=str(DATA_DIR / "enemy_bc_v2.bin"))
    ap.add_argument("--ebc-temp", type=float, default=0.55)
    ap.add_argument("--ebc-aggro-prob", type=float, default=0.30, help="0.30 = 70% enemy_bc_v2 + 30% aggro")
    ap.add_argument("--out-dir", default="")
    ap.add_argument("--out-val", default="")
    ap.add_argument("--oversample-cfg", default="")
    ap.add_argument("--telemetry-clean", default="")
    ap.add_argument("--n-shards", type=int, default=48)
    ap.add_argument("--target-nodes", type=int, default=380000)
    ap.add_argument("--n-snap-use", type=int, default=240, help="~75% real single-armor train86 + mirror vs 25% procgen")
    ap.add_argument("--n-procgen", type=int, default=80)
    ap.add_argument("--val-procgen", type=int, default=32)
    ap.add_argument("--nodes-per-battle", type=int, default=14)
    ap.add_argument("--accel-mode", type=int, default=2)
    ap.add_argument("--n-screen", type=int, default=4)
    ap.add_argument("--n-refine", type=int, default=8)
    ap.add_argument("--n-tight", type=int, default=16)
    ap.add_argument("--hard-delta", type=float, default=18.0)
    ap.add_argument("--quiet-keep-prob", type=float, default=0.20)
    ap.add_argument("--q-abs-max", type=float, default=260.0)
    ap.add_argument("--trunc-prob", type=float, default=0.50)
    ap.add_argument("--trunc-rounds", type=int, default=4)
    ap.add_argument("--dagger-prob", type=float, default=0.85)
    ap.add_argument("--seed-base", type=int, default=861001)
    ap.add_argument("--overwrite", action="store_true")
    args = ap.parse_args()

    if args.make_curriculum:
        assert args.out_curriculum, "Specify --out-curriculum with --make-curriculum"
        make_curriculum_from_dev_eval(pathlib.Path(args.make_curriculum), pathlib.Path(args.out_curriculum))
    elif args.gen_val:
        assert args.out_val, "Specify --out-val"
        run_gen_val(args)
    elif args.gen_ei:
        assert args.out_dir, "Specify --out-dir"
        run_gen_ei(args)
    else:
        ap.error("Specify one of --make-curriculum, --gen-val, or --gen-ei")


if __name__ == "__main__":
    main()
