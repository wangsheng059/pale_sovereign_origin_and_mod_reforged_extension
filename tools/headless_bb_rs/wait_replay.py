"""Paired wait audit. Run from the crate root on local, public-observation requests."""
import argparse
import collections
import hashlib
import json
import os
from pathlib import Path
from statistics import mean
import subprocess


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(args):
    models = [Path("../../../plan_b_ai").resolve() / name for name in
              ("gen88_afterstate.onnx", "gen88_afterstate_head.bin", "enemy_bc_v6.1.bin")]
    rows = [json.loads(line) for path in args.files for line in path.read_bytes().splitlines()][:args.limit]
    for row in rows:
        if args.trace:
            row["debug_4table"] = True
        if not args.cap:
            assert all(row[k] == v for k, v in dict(budget_ms=500, criticalBudgetMs=1000,
                                                    n_beliefs=16, puct_max_depth=8).items())
            assert not row.get("wide_budget") and not row.get("wideBudget")
    n = len(rows)
    first = [0, min(3, n-1), n//3, n//2, n*2//3, n-1]
    data = ("\n".join(json.dumps(r, separators=(",", ":"), sort_keys=True)
                      for r in [rows[i] for i in first] + rows*args.repeat)+"\n").encode()
    binary = digest(args.exe)
    env = dict(os.environ, RAYON_NUM_THREADS="32", ORT_TRT_CACHE_DIR=str(Path("target/.trt_cache").resolve()))
    env.pop("PLANB_WAIT_HOLDOUT",None)
    if args.holdout:
        if not args.trace or not args.cap:
            raise ValueError("Held-out simulations require fixed offline trace replay")
        env["PLANB_WAIT_HOLDOUT"] = str(args.holdout)
    if args.profile:
        env["PLANB_PROFILE"] = "1"
    else:
        env.pop("PLANB_PROFILE", None)
    command = [args.exe.resolve(), "--standard-budget", "--replay-stdin", str(args.cap),
               "--model", models[0], "--head", models[1], "--enemy-bc", models[2]]
    proc = subprocess.run(command, input=data, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          env=env, timeout=120+max(4,args.cap/250)*len(rows)*args.repeat)
    lines = proc.stdout.decode(errors="replace").splitlines()
    results = [json.loads(s[7:]) for s in lines if s.startswith("REPLAY ")]
    if proc.returncode or not any("Enemy BC loaded:" in s for s in lines) or len(results) != n*args.repeat+6:
        raise RuntimeError((proc.returncode, len(results), [s[:250] for s in lines if not s.startswith("REPLAY ")][-10:]))
    assert binary == digest(args.exe)
    cases = {}
    for i, r in enumerate(results[6:]):
        assert r["ok"] and r["resolved_root_id"] == rows[i%n]["rootId"] and r["ep"] == "TensorrtExecutionProvider(FP16)"
        assert 0 <= r["max_depth"] <= 8
        if args.trace:
            assert "wait_trace" in r and len(r["rust_post_prune"]) == len(r["cand_q"])
            counted = sum(s[0] for arm in r["wait_trace"]["completed"] for s in arm)
            assert counted == r["total_sims"], (i,counted,r["total_sims"])
            if args.holdout:
                assert len(r["wait_trace"]["holdout"]) == args.holdout
        case = cases.setdefault(f"extra/{i%n}", dict(first=r, depth=[], ms=[], sims=[]))
        for key, value in zip(("ms", "depth", "sims"), ("elapsed_ms", "max_depth", "total_sims")):
            case[key].append(r[value])
        if args.cap:
            ignore = {"elapsed_ms", "nn_ms"}
            assert {k for k in r.keys() | case["first"].keys() if r.get(k) != case["first"].get(k)} <= ignore, i
    summary = summarize([v["first"] for v in cases.values()])
    report = dict(binary=binary, identity=dict(inputs=hashlib.sha256(data).hexdigest(), cap=args.cap,
                  standard=True, models={p.name:digest(p) for p in models}, warmup=first, repeat=args.repeat),
                  summary=summary, cases=cases)
    if args.profile:
        report["profile_with_warmup"] = next(json.loads(l[8:]) for l in lines if l.startswith("PROFILE "))
    if args.holdout:
        report["holdout_samples"] = args.holdout
    args.output.write_text(json.dumps(report, separators=(",", ":")), "utf8")
    print(args.output, summary, flush=True)


def summarize(results):
    stats = collections.Counter()
    cov = [0]*5
    for r in results:
        stats["requests"] += 1
        stats["two"] += len(r["cand_q"]) == 2
        if r["action_kind"] == "wait":
            stats["base_wait" if r["base_materialized"] else "explicit_wait"] += 1
        if "wait_trace" not in r:
            continue
        t = r["wait_trace"]
        if t["completed"]:
            stats["stage_two_references"] += t["completed"][0][1][0]
            stats["stage_two_pairs"] += sum(arm[1][0] for arm in t["completed"][1:])
        base = r["base_probe"] or {}
        if 16 in t["same"]:
            stats["same16"] += 1
            stats["same16_wait"] += base.get("kind") == 1
        kinds = [c["kind"] for c in r["rust_post_prune"]]
        if r.get("shared_with_base"):
            stats["shared"] += 1
            kinds[0] = r["shared_with_base"]["kind"]
            stats["shared_wait"] += kinds[0] == 1
            if "shared_checks" in t:
                assert t["shared_checks"] == [16,16,16], (r["resolved_root_id"], t["shared_checks"])
                stats["shared_verified"] += 1
        waits = [i for i,k in enumerate(kinds) if k == 1 or (k == 0 and t["first_wait"][i] == 16)]
        now = [i for i,k in enumerate(kinds) if k not in (0,1,57)]
        stats["base_and_wait_only"] += sorted(kinds) == [0,1]
        stats["no_explicit_now"] += not now
        for i in waits:
            for window in t["windows"][i]:
                if len(window) > 9 and window[2] and window[6]:
                    stats["window_resumed_and_next"] += 1
                    stats["window_consecutive"] += window[8] == 0
                    stats["window_no_foe_between"] += window[9] == 0
                    stats["window_paid_no_foe_between"] += window[3] and window[9] == 0
            for stage in t["completed"][i:i+1]:
                for counts in stage:
                    cov = [a+b for a,b in zip(cov,counts)]
        if not waits or not now:
            continue
        stats["comparable"] += 1
        q = [mean(x[1] for x in v) for v in t["windows"]]
        def gap(a):
            return max(a[i] for i in waits) - max(a[i] for i in now)
        for key in ("nn_probs","calibrated","cand_q"):
            scores = t.get(key) if key == "calibrated" else r.get(key)
            if not scores:
                continue
            if gap(q) > 0 and gap(scores) < 0:
                stats[key+"_below_window"] += 1
            if gap(q) < 0 and gap(scores) > 0:
                stats[key+"_above_window"] += 1
            if gap(q)*gap(scores) < 0:
                stats[key+"_regret"] += abs(gap(q))
    return dict(stats, coverage=cov, depth=mean(r["max_depth"] for r in results),
                sims_per_sec=1000*sum(r["total_sims"] for r in results)/sum(r["elapsed_ms"] for r in results))


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("exe", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("files", type=Path, nargs="+")
    p.add_argument("--cap", type=int, choices=(0,448,1536), default=448)
    p.add_argument("--trace", action="store_true", help="Use a decision-trace build")
    p.add_argument("--profile", action="store_true", help="Collect stage counters separately from acceptance timing")
    p.add_argument("--repeat", type=int, default=1)
    p.add_argument("--limit", type=int)
    p.add_argument("--holdout",type=int,choices=(32,64,128))
    run(p.parse_args())
