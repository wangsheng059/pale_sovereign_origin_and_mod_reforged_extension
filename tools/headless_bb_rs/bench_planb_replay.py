"""Replay the same recorded boards through a local Release server, without opening a port."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import statistics
import subprocess

ROOT = Path(__file__).resolve().parents[3]
CASES = {
    "G90_NOBLE_MIRROR": (8, 51, 102),
    "G90_STH_01": (10, 69, 139),
    "G90_UNH_01": (8, 44, 88),
    "G91_CAMP_GOB_01": (12, 80, 160),
    "G91_SPW_CHOSEN_01": (6, 30, 59),
    "G91_SPW_ORC_01": (9, 53, 108),
    "G92_BARB_SNOW_01": (9, 52, 103),
    "G92_PAL_ANC_01": (9, 54, 109),
}


def requests(folder):
    for battle, indices in CASES.items():
        lines = (folder / battle / "diff.jsonl").read_text(encoding="utf-8").splitlines()
        for idx in indices:
            record = json.loads(lines[idx])
            payload = dict(record["live"], rootId=record["root_id"], crn_seed=record["crn_seed"])
            yield f"{battle}/{idx}", json.dumps(payload, sort_keys=True, separators=(",", ":"))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--exe", type=Path, default=Path("target/release/plan_b_server.exe"))
    ap.add_argument("--models", type=Path, default=ROOT / "plan_b_ai")
    ap.add_argument("--records", type=Path, default=ROOT / "claude_project/g92/live_ab")
    ap.add_argument("--extra-boards", type=Path, help="append fixed JSONL replay requests with rootId and crn_seed")
    ap.add_argument("--cap", type=int, default=448, help="0 uses the selected time budget")
    ap.add_argument("--standard-budget", action="store_true",
                    help="match private launcher timing (500/1000 ms); default uses the server's wide mode")
    ap.add_argument("--repeat", type=int, default=3)
    ap.add_argument("--threads", type=int, default=32)
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--compare", type=Path, help="check fixed-cap results against a previous JSON report")
    args = ap.parse_args()
    if args.repeat < 1 or args.cap < 0 or args.threads < 1 or (args.compare and not args.cap):
        ap.error("positive repeats and threads required, comparisons require a positive cap")
    if args.compare and args.output.resolve() == args.compare.resolve():
        ap.error("choose an output separate from the reference")
    cases = list(requests(args.records))
    if args.extra_boards:
        for i, line in enumerate(args.extra_boards.read_text(encoding="utf-8").splitlines()):
            payload = json.loads(line)
            if not {"rootId", "crn_seed"} <= payload.keys():
                ap.error(f"extra board {i} requires rootId and crn_seed")
            cases.append((f"extra/{i}", json.dumps(payload, sort_keys=True, separators=(",", ":"))))
    data = ("\n".join(line for _, line in cases) + "\n").encode()
    models = [args.models / f for f in ("gen88_afterstate.onnx", "gen88_afterstate_head.bin", "enemy_bc_v6.1.bin")]
    identity = dict(cap=args.cap, inputs=hashlib.sha256(data).hexdigest(),
                    models={m.name: hashlib.sha256(m.read_bytes()).hexdigest() for m in models})
    # Preserve historical wide-mode identities and reject cross-budget comparisons.
    if args.standard_budget:
        identity["standard_budget"] = True
    reference = json.loads(args.compare.read_text(encoding="utf-8")) if args.compare else None
    if reference and reference["identity"] != identity:
        ap.error("different inputs, models, cap or budget mode")
    env = dict(os.environ, RAYON_NUM_THREADS=str(args.threads),
               ORT_TRT_CACHE_DIR=str(Path("target/.trt_cache").resolve()))
    cmd = [args.exe.resolve(), "--replay-stdin", str(args.cap), "--model", models[0],
           "--head", models[1], "--enemy-bc", models[2]]
    if args.standard_budget:
        cmd.append("--standard-budget")
    # Warm the same set of batch shapes before measuring any timed runs.
    proc = subprocess.run(cmd, input=data * (args.repeat + 1), stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, env=env, timeout=180 * (args.repeat + 1))
    lines = proc.stdout.decode(errors="replace").splitlines()
    rows = [json.loads(line[7:]) for line in lines if line.startswith("REPLAY ")]
    n = len(cases)
    if proc.returncode or len(rows) != n * (args.repeat + 1):
        raise SystemExit(f"exit={proc.returncode}, next input={cases[len(rows) % n][0]}\n" +
                         "\n".join(line for line in lines if not line.startswith("REPLAY "))[-1500:])
    if not any("Enemy BC loaded:" in line for line in lines):
        raise SystemExit("missing enemy model")
    results = {}
    errors = []
    totals = [0.0] * args.repeat
    sims = [0] * args.repeat
    for i, row in enumerate(rows):
        key = cases[i % n][0]
        if not row.get("ok") or row.get("total_sims", 0) <= 0 or row.get("ep") != "TensorrtExecutionProvider(FP16)":
            raise SystemExit(f"{key}: incomplete search or unexpected provider: {row}")
        elapsed = row.pop("elapsed_ms")
        row.pop("nn_ms")
        row.pop("payload_bytes")
        if i < n:
            continue
        rep = i // n - 1
        totals[rep] += elapsed
        sims[rep] += row["total_sims"]
        item = results.setdefault(key, dict(first=row, ms=[], sims=[], depth=[]))
        item["ms"].append(elapsed)
        item["sims"].append(row["total_sims"])
        item["depth"].append(row["max_depth"])
        if args.cap:
            expected = reference["cases"][key]["first"] if reference else item["first"]
            changed = [k for k in sorted(set(row) | set(expected)) if k not in row or k not in expected or row[k] != expected[k]]
            if changed:
                errors.append((key, rep, changed))
    rates = [round(1000 * count / ms, 1) for count, ms in zip(sims, totals)]
    summary = dict(threads=args.threads, total_ms=[round(t, 2) for t in totals], sims=sims,
                   sims_per_sec=rates, median_sims_per_sec=statistics.median(rates), mismatches=errors)
    report = dict(identity=identity, budget_mode="standard" if args.standard_budget else "server_default", binary=hashlib.sha256(args.exe.read_bytes()).hexdigest(),
                  summary=summary, cases=results)
    for line in lines:
        if line.startswith("PROFILE "):
            report["profile_including_warmup"] = json.loads(line[8:])
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary))
    if errors:
        raise SystemExit("fixed-cap decision mismatch")


if __name__ == "__main__":
    main()
