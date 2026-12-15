#!/usr/bin/env python3
"""Gen 88.5 Isolated Two-Port Serial-GPU AI Mirror Arena (`bench_mirror_arena_rs.py`).

Launches TWO completely isolated worker subprocesses on separate local TCP ports (Arm A vs Arm B),
each loading its OWN `headless_bb_rs.pyd`, ONNX weights, `G88H` CPU head, and `enemy_bc.bin`.
The referee strictly serializes decision requests so only ONE worker touches the RTX 4090 GPU at any
moment (zero GPU contention) while asserting bit-identical `state_hash` lockstep after every single action.

For each symmetric mirror seed `i in 0..N-1`, runs BOTH home/away orientations:
  - `A_home`: Side 0 = Arm A, Side 1 = Arm B
  - `B_home`: Side 0 = Arm B, Side 1 = Arm A
Total = `2N` games. Reports paired win rate, 20,000-iteration paired Bootstrap 95% CI, paired CoreDead
delta, first-mover symmetry audit, and per-arm P50/P95/Max latency & avg sims.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import socket
import subprocess
import sys
import time
import zlib
from typing import Dict, List, Optional, Tuple

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def _sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest().upper()


def _find_ort_dll() -> str:
    cands = [
        pathlib.Path(os.environ.get("APPDATA", "")) / "Python/Python312/site-packages/onnxruntime/capi/onnxruntime.dll",
        pathlib.Path(sys.prefix) / "Lib/site-packages/onnxruntime/capi/onnxruntime.dll",
        MOD_SRC.parent / "plan_b_ai" / "onnxruntime.dll",
    ]
    for p in cands:
        if p.exists():
            return str(p)
    import onnxruntime  # type: ignore

    p = pathlib.Path(onnxruntime.__file__).resolve().parent / "capi" / "onnxruntime.dll"
    assert p.exists(), f"onnxruntime.dll not found near {onnxruntime.__file__}"
    return str(p)


def _send_msg(conn: socket.socket, obj: dict) -> None:
    raw = (json.dumps(obj, separators=(",", ":")) + "\n").encode("utf-8")
    conn.sendall(raw)


def _recv_msg(rfile) -> Optional[dict]:
    line = rfile.readline()
    if not line:
        return None
    return json.loads(line.decode("utf-8"))


def run_worker_server(args) -> None:
    """Isolated arm worker process listening on `127.0.0.1:<port>`."""
    pyd_path = pathlib.Path(args.pyd).resolve()
    assert pyd_path.exists(), f"Missing pyd: {pyd_path}"
    # Load the exact requested `.pyd` binary via importlib without polluting with other copies
    import importlib.util

    spec = importlib.util.spec_from_file_location("headless_bb_rs", str(pyd_path))
    assert spec is not None and spec.loader is not None
    rs = importlib.util.module_from_spec(spec)
    sys.modules["headless_bb_rs"] = rs
    spec.loader.exec_module(rs)

    if args.trt_cache_dir:
        os.environ["ORT_TRT_CACHE_DIR"] = str(pathlib.Path(args.trt_cache_dir).resolve())

    dll_path = _find_ort_dll()
    ep = rs.ort_load_models_ext(
        afterstate_path=str(pathlib.Path(args.onnx).resolve()),
        dll_path=dll_path,
        use_gpu=True,
        prefer_trt=not args.no_trt,
    )
    rs.ort_load_afterstate_head(str(pathlib.Path(args.head).resolve()))
    if args.enemy_bc and args.enemy_bc.upper() != "CLEAR":
        ok = rs.ebc_load_model(str(pathlib.Path(args.enemy_bc).resolve()))
        assert ok, f"Failed to load enemy_bc: {args.enemy_bc}"
    else:
        rs.ebc_clear_model()
    rs.set_expected_afterstate_prior_rs(True)

    cfg_json = args.cfg_json
    meta = {
        "arm": args.arm_name,
        "port": args.worker_port,
        "pyd": str(pyd_path),
        "pyd_sha256": _sha256_file(pyd_path)[:16],
        "onnx": pathlib.Path(args.onnx).name,
        "onnx_sha256": _sha256_file(pathlib.Path(args.onnx))[:16],
        "head": pathlib.Path(args.head).name,
        "enemy_bc": pathlib.Path(args.enemy_bc).name if args.enemy_bc else "none",
        "ep": ep,
    }

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", args.worker_port))
    srv.listen(2)
    print(f"READY {json.dumps(meta, separators=(',', ':'))}", flush=True)

    sess = None
    try:
        conn, _ = srv.accept()
        with conn:
            rfile = conn.makefile("rb")
            while True:
                req = _recv_msg(rfile)
                if req is None:
                    break
                cmd = req.get("cmd")
                if cmd == "ping":
                    _send_msg(conn, {"ok": True, "meta": meta})
                elif cmd == "warmup":
                    rs.ort_predict_afterstate_json(req["snap_json"])
                    _send_msg(conn, {"ok": True})
                elif cmd == "start":
                    sess = rs.MirrorArenaSession(req["snap_json"], int(req["seed"]), int(req.get("max_rounds", 32)))
                    st = json.loads(sess.status())
                    _send_msg(conn, {"ok": True, "status": st})
                elif cmd == "decide":
                    assert sess is not None
                    dec = json.loads(sess.decide_step(cfg_json))
                    _send_msg(conn, {"ok": True, "decision": dec})
                elif cmd == "apply":
                    assert sess is not None
                    st = json.loads(sess.apply_step(json.dumps(req["decision"], separators=(",", ":"))))
                    _send_msg(conn, {"ok": True, "status": st})
                elif cmd == "finish":
                    assert sess is not None
                    res = json.loads(sess.finish_result())
                    sess = None
                    _send_msg(conn, {"ok": True, "result": res})
                elif cmd == "shutdown":
                    _send_msg(conn, {"ok": True})
                    break
                else:
                    _send_msg(conn, {"ok": False, "error": f"unknown cmd {cmd}"})
    finally:
        srv.close()


class _WorkerClient:
    def __init__(self, proc: subprocess.Popen, port: int, meta: dict):
        self.proc = proc
        self.port = port
        self.meta = meta
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=180.0)
        self.rfile = self.sock.makefile("rb")

    def rpc(self, payload: dict) -> dict:
        _send_msg(self.sock, payload)
        resp = _recv_msg(self.rfile)
        if resp is None or not resp.get("ok"):
            raise RuntimeError(f"Worker RPC failed on port {self.port}: {resp}")
        return resp

    def close(self) -> None:
        try:
            self.rpc({"cmd": "shutdown"})
        except Exception:
            pass
        try:
            self.rfile.close()
            self.sock.close()
        except Exception:
            pass
        try:
            self.proc.wait(timeout=10)
        except Exception:
            self.proc.kill()


def _spawn_worker(
    arm_name: str,
    port: int,
    pyd: str,
    onnx: str,
    head: str,
    enemy_bc: str,
    cfg_json: str,
    trt_cache_dir: str,
    no_trt: bool,
) -> _WorkerClient:
    cmd = [
        sys.executable,
        "-B",
        str(pathlib.Path(__file__).resolve()),
        "--worker-port",
        str(port),
        "--arm-name",
        arm_name,
        "--pyd",
        pyd,
        "--onnx",
        onnx,
        "--head",
        head,
        "--enemy-bc",
        enemy_bc,
        "--cfg-json",
        cfg_json,
        "--trt-cache-dir",
        trt_cache_dir,
    ]
    if no_trt:
        cmd.append("--no-trt")
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    assert proc.stdout is not None
    meta = None
    t0 = time.time()
    lines = []
    while time.time() - t0 < 240.0:
        line = proc.stdout.readline()
        if not line:
            if proc.poll() is not None:
                raise RuntimeError(f"Worker {arm_name} exited early ({proc.returncode}):\n" + "".join(lines[-30:]))
            time.sleep(0.05)
            continue
        lines.append(line)
        if line.startswith("READY "):
            meta = json.loads(line[6:].strip())
            break
    if meta is None:
        proc.kill()
        raise RuntimeError(f"Worker {arm_name} failed to start:\n" + "".join(lines[-30:]))
    return _WorkerClient(proc, port, meta)


def _summarize_lats(lats: List[float], sims: List[int]) -> dict:
    if not lats:
        return {"nodes": 0, "p50_ms": 0.0, "p95_ms": 0.0, "max_ms": 0.0, "avg_sims": 0.0}
    s = sorted(lats)
    return {
        "nodes": len(s),
        "p50_ms": round(s[len(s) // 2], 2),
        "p95_ms": round(s[min(len(s) - 1, int(len(s) * 0.95))], 2),
        "max_ms": round(s[-1], 2),
        "avg_sims": round(sum(sims) / max(1, len(sims)), 1),
    }


def _paired_bootstrap_ci(vals: List[float], n_boot: int = 20000, seed: int = 88501) -> Tuple[float, float]:
    if not vals:
        return 0.0, 0.0
    arr = np.asarray(vals, dtype=np.float64)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, len(arr), size=(n_boot, len(arr)))
    means = arr[idx].mean(axis=1)
    return float(np.quantile(means, 0.025)), float(np.quantile(means, 0.975))


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def run_arena(args) -> dict:
    bundle_p = pathlib.Path(args.bundle)
    if not bundle_p.exists():
        bundle_p = DATA_DIR / args.bundle
    assert bundle_p.exists(), f"Missing mirror bundle: {bundle_p}"
    raw_b = json.loads(bundle_p.read_text("utf-8"))
    snaps = raw_b["snapshots"]
    keys = sorted(snaps.keys())
    if args.pairs > 0:
        keys = keys[: args.pairs]

    base_cfg_a = {
        "arm": "planb",
        "rust_budget_ms": int(args.budget_ms),
        "critical_rust_budget_ms": int(args.crit_budget_ms),
        "dynamic_critical_budget": True,
        "wide_budget": bool(args.wide_budget),
        "max_sims": int(args.max_sims),
        "n_beliefs": 16,
        "puct_max_depth": 8,
        "enable_fast_screen": False,
        "expected_afterstate": True,
        "phase_eb": True,
        "soft_guardrails": True,
        "max_rounds": int(args.max_rounds),
    }
    if args.cfg_a_json:
        base_cfg_a.update(json.loads(args.cfg_a_json))
    base_cfg_b = dict(base_cfg_a)
    if args.cfg_b_json:
        base_cfg_b.update(json.loads(args.cfg_b_json))

    port_a = args.port_a if args.port_a > 0 else _free_port()
    port_b = args.port_b if args.port_b > 0 else _free_port()
    while port_b == port_a:
        port_b = _free_port()

    trt_dir = os.environ.get("ORT_TRT_CACHE_DIR") or str((DATA_DIR / ".trt_cache").resolve())
    print(
        f"=== [GEN 88.5 ISOLATED 2-PORT MIRROR ARENA] pairs={len(keys)} ({len(keys)*2} games) | "
        f"ArmA={args.label_a} (:{port_a}) vs ArmB={args.label_b} (:{port_b}) | "
        f"wide={int(args.wide_budget)} budget={args.budget_ms}/{args.crit_budget_ms}ms sims={args.max_sims} ===",
        flush=True,
    )

    wa = _spawn_worker(
        args.label_a, port_a, args.pyd_a, args.onnx_a, args.head_a, args.ebc_a,
        json.dumps(base_cfg_a, separators=(",", ":")), trt_dir, args.no_trt,
    )
    wb = _spawn_worker(
        args.label_b, port_b, args.pyd_b, args.onnx_b, args.head_b, args.ebc_b,
        json.dumps(base_cfg_b, separators=(",", ":")), trt_dir, args.no_trt,
    )

    # Load any resumed games
    resume_path = pathlib.Path(args.resume_jsonl) if args.resume_jsonl else None
    completed: Dict[Tuple[str, str], dict] = {}
    if resume_path and resume_path.exists():
        for line in resume_path.read_text("utf-8").splitlines():
            if not line.strip():
                continue
            r = json.loads(line)
            completed[(r["key"], r["orientation"])] = r
        print(f"  Resumed {len(completed)} completed games from {resume_path}", flush=True)

    t_all = time.perf_counter()
    games: List[dict] = []
    try:
        # Warm up both workers serially on first snapshot (zero GPU overlap)
        first_snap_str = json.dumps(snaps[keys[0]], separators=(",", ":"))
        wa.rpc({"cmd": "warmup", "snap_json": first_snap_str})
        wb.rpc({"cmd": "warmup", "snap_json": first_snap_str})

        for pi, key in enumerate(keys):
            snap = snaps[key]
            snap_str = json.dumps(snap, separators=(",", ":"))
            seed = (zlib.crc32(f"g885_mirror_arena:{key}".encode("utf-8")) & 0x7FFFFFFF) % 900000 + 1000

            for orient in ("A_home", "B_home"):
                if (key, orient) in completed:
                    games.append(completed[(key, orient)])
                    continue

                side0_w, side1_w = (wa, wb) if orient == "A_home" else (wb, wa)
                st_a = wa.rpc({"cmd": "start", "snap_json": snap_str, "seed": seed, "max_rounds": int(args.max_rounds)})["status"]
                st_b = wb.rpc({"cmd": "start", "snap_json": snap_str, "seed": seed, "max_rounds": int(args.max_rounds)})["status"]
                assert st_a["state_hash"] == st_b["state_hash"], f"Initial hash mismatch on {key}!"

                step_cnt = 0
                cur_st = st_a
                while not cur_st["done"]:
                    owner = side0_w if cur_st["acting_side"] == 0 else side1_w
                    dec = owner.rpc({"cmd": "decide"})["decision"]
                    st_a = wa.rpc({"cmd": "apply", "decision": dec})["status"]
                    st_b = wb.rpc({"cmd": "apply", "decision": dec})["status"]
                    if st_a["state_hash"] != st_b["state_hash"] or st_a["done"] != st_b["done"]:
                        raise RuntimeError(
                            f"Lockstep state hash divergence at step {step_cnt} on {key} ({orient}): "
                            f"A={st_a} vs B={st_b}"
                        )
                    cur_st = st_a
                    step_cnt += 1

                res_a = wa.rpc({"cmd": "finish"})["result"]
                res_b = wb.rpc({"cmd": "finish"})["result"]
                assert res_a["won"] == res_b["won"] and res_a["rounds"] == res_b["rounds"]

                # Map Side 0 / Side 1 results back to Arm A / Arm B
                if orient == "A_home":
                    a_won = float(res_a["won"])
                    b_won = 1.0 - a_won
                    a_cd = float(res_a["core_dead"])
                    b_cd = float(res_a["e_core_dead"])
                    a_tel = res_a["side0"]
                    b_tel = res_b["side1"]
                else:
                    b_won = float(res_a["won"])
                    a_won = 1.0 - b_won
                    b_cd = float(res_a["core_dead"])
                    a_cd = float(res_a["e_core_dead"])
                    b_tel = res_b["side0"]
                    a_tel = res_a["side1"]

                rec = {
                    "pair_idx": pi,
                    "key": key,
                    "origin": str(snap.get("origin", "")),
                    "difficulty": str(snap.get("difficulty", "")),
                    "terrain": str(snap.get("terrain", "")),
                    "seed": seed,
                    "orientation": orient,
                    "steps": step_cnt,
                    "rounds": int(res_a["rounds"]),
                    "timed_out": int(res_a["timed_out"]),
                    "a_won": a_won,
                    "b_won": b_won,
                    "a_core_dead": a_cd,
                    "b_core_dead": b_cd,
                    "side0_won": float(res_a["won"]),
                    "a_nodes": int(a_tel["nodes"]),
                    "b_nodes": int(b_tel["nodes"]),
                    "a_lats": a_tel["latencies_ms"],
                    "b_lats": b_tel["latencies_ms"],
                    "a_sims": a_tel["sims_per_node"],
                    "b_sims": b_tel["sims_per_node"],
                    "wall_sec": round(float(res_a["wall_sec"]), 2),
                }
                games.append(rec)
                if resume_path:
                    resume_path.parent.mkdir(parents=True, exist_ok=True)
                    with resume_path.open("a", encoding="utf-8") as f:
                        f.write(json.dumps(rec, separators=(",", ":")) + "\n")

            # Pair summary log
            g_pair = [g for g in games if g["key"] == key]
            b_sc = sum(g["b_won"] for g in g_pair) / max(1, len(g_pair))
            tot_b = sum(g["b_won"] for g in games)
            print(
                f"  [pair {pi+1:2d}/{len(keys)}] {snap.get('origin',''):14s} {snap.get('difficulty',''):5s} | "
                f"pair_B={b_sc*100:5.1f}% | cum_B={tot_b:4.1f}/{len(games)} ({tot_b/len(games)*100:5.1f}%) | "
                f"elapsed={time.perf_counter()-t_all:.1f}s",
                flush=True,
            )
    finally:
        meta_a = wa.meta
        meta_b = wb.meta
        wa.close()
        wb.close()

    # Paired aggregation across seeds
    by_key: Dict[str, List[dict]] = {}
    for g in games:
        by_key.setdefault(g["key"], []).append(g)
    pair_b_wr = [sum(x["b_won"] for x in lst) / len(lst) for lst in by_key.values()]
    pair_cd_diff = [sum(x["b_core_dead"] - x["a_core_dead"] for x in lst) / len(lst) for lst in by_key.values()]
    wr_lo, wr_hi = _paired_bootstrap_ci(pair_b_wr, n_boot=20000, seed=88501)
    cd_lo, cd_hi = _paired_bootstrap_ci(pair_cd_diff, n_boot=20000, seed=88502)

    b_total = sum(g["b_won"] for g in games)
    a_total = sum(g["a_won"] for g in games)
    side0_total = sum(g["side0_won"] for g in games)
    n_games = len(games)
    a_lats = [x for g in games for x in g["a_lats"]]
    b_lats = [x for g in games for x in g["b_lats"]]
    a_sims = [x for g in games for x in g["a_sims"]]
    b_sims = [x for g in games for x in g["b_sims"]]
    a_tel_s = _summarize_lats(a_lats, a_sims)
    b_tel_s = _summarize_lats(b_lats, b_sims)

    a_home_g = [g for g in games if g["orientation"] == "A_home"]
    b_home_g = [g for g in games if g["orientation"] == "B_home"]

    summary = {
        "label_a": args.label_a,
        "label_b": args.label_b,
        "arm_a_meta": meta_a,
        "arm_b_meta": meta_b,
        "bundle": str(bundle_p.name),
        "n_pairs": len(by_key),
        "n_games": n_games,
        "b_wins": round(b_total, 2),
        "a_wins": round(a_total, 2),
        "b_win_rate": round(b_total / max(1, n_games), 4),
        "b_paired_bootstrap_95": [round(wr_lo, 4), round(wr_hi, 4)],
        "b_when_A_home_wr": round(sum(g["b_won"] for g in a_home_g) / max(1, len(a_home_g)), 4),
        "b_when_B_home_wr": round(sum(g["b_won"] for g in b_home_g) / max(1, len(b_home_g)), 4),
        "side0_win_rate": round(side0_total / max(1, n_games), 4),
        "a_core_dead_mean": round(sum(g["a_core_dead"] for g in games) / max(1, n_games), 4),
        "b_core_dead_mean": round(sum(g["b_core_dead"] for g in games) / max(1, n_games), 4),
        "delta_core_dead_b_minus_a": round(sum(pair_cd_diff) / max(1, len(pair_cd_diff)), 4),
        "delta_cd_bootstrap_95": [round(cd_lo, 4), round(cd_hi, 4)],
        "timeouts": sum(g["timed_out"] for g in games),
        "arm_a_telemetry": a_tel_s,
        "arm_b_telemetry": b_tel_s,
        "wall_sec": round(time.perf_counter() - t_all, 2),
        "games": [
            {k: v for k, v in g.items() if k not in ("a_lats", "b_lats", "a_sims", "b_sims")}
            for g in games
        ],
    }

    print("\n" + "=" * 92)
    print(f"ISOLATED 2-PORT MIRROR ARENA: [{args.label_b}] vs [{args.label_a}] ({len(by_key)} pairs = {n_games} games)")
    print("=" * 92)
    print(
        f"  {args.label_b} Win Rate: {b_total:.1f}/{n_games} ({summary['b_win_rate']*100:.2f}%) | "
        f"Paired Boot 95% CI=[{wr_lo*100:.2f}%, {wr_hi*100:.2f}%] | Side0 bias={summary['side0_win_rate']*100:.2f}%"
    )
    print(
        f"  CoreDead: {args.label_a}={summary['a_core_dead_mean']:.3f} vs {args.label_b}={summary['b_core_dead_mean']:.3f} | "
        f"Delta(B-A)={summary['delta_core_dead_b_minus_a']:+.3f} (95% CI=[{cd_lo:+.3f}, {cd_hi:+.3f}]) | TO={summary['timeouts']}"
    )
    print(f"  {args.label_a} Telemetry: {a_tel_s}")
    print(f"  {args.label_b} Telemetry: {b_tel_s}")
    print(f"  Total Wall: {summary['wall_sec']:.1f}s")

    if args.out_json:
        out_p = pathlib.Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(json.dumps(summary, indent=2), encoding="utf-8")
        print(f"Saved arena summary to {out_p}", flush=True)
    return summary


def main() -> None:
    ap = argparse.ArgumentParser()
    # Worker mode flags
    ap.add_argument("--worker-port", type=int, default=0)
    ap.add_argument("--arm-name", default="")
    ap.add_argument("--pyd", default="")
    ap.add_argument("--onnx", default="")
    ap.add_argument("--head", default="")
    ap.add_argument("--enemy-bc", default="")
    ap.add_argument("--cfg-json", default="{}")
    ap.add_argument("--trt-cache-dir", default="")

    # Coordinator mode flags
    ap.add_argument("--bundle", default="snapshots_mirror_arena36_gen885.json")
    ap.add_argument("--pairs", type=int, default=12)
    ap.add_argument("--label-a", default="Anchor0")
    ap.add_argument("--label-b", default="Candidate")
    ap.add_argument("--pyd-a", default=str(MOD_SRC / "tools/headless_bb/headless_bb_rs.pyd"))
    ap.add_argument("--pyd-b", default=str(MOD_SRC / "tools/headless_bb/headless_bb_rs.pyd"))
    ap.add_argument("--onnx-a", default=str(DATA_DIR / "gen88_afterstate.onnx"))
    ap.add_argument("--onnx-b", default=str(DATA_DIR / "gen88_afterstate.onnx"))
    ap.add_argument("--head-a", default=str(DATA_DIR / "gen88_afterstate_head.bin"))
    ap.add_argument("--head-b", default=str(DATA_DIR / "gen88_afterstate_head.bin"))
    ap.add_argument("--ebc-a", default=str(DATA_DIR / "enemy_bc_v4.bin"))
    ap.add_argument("--ebc-b", default=str(DATA_DIR / "enemy_bc_v4.bin"))
    ap.add_argument("--cfg-a-json", default="")
    ap.add_argument("--cfg-b-json", default="")
    ap.add_argument("--port-a", type=int, default=0)
    ap.add_argument("--port-b", type=int, default=0)
    ap.add_argument("--budget-ms", type=int, default=500)
    ap.add_argument("--crit-budget-ms", type=int, default=1000)
    ap.add_argument("--wide-budget", action="store_true")
    ap.add_argument("--max-sims", type=int, default=0)
    ap.add_argument("--max-rounds", type=int, default=32)
    ap.add_argument("--no-trt", action="store_true")
    ap.add_argument("--resume-jsonl", default="")
    ap.add_argument("--out-json", default="")
    args = ap.parse_args()

    if args.worker_port > 0:
        run_worker_server(args)
    else:
        run_arena(args)


if __name__ == "__main__":
    main()
