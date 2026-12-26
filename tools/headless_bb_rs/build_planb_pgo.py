"""Build a portable Windows PGO candidate from recorded JSONL snapshots, without deployment."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
TARGET = "x86_64-pc-windows-msvc"


def training_data(inputs):
    # Take four distinct battles from each file, independently of the timing suite.
    for path in inputs:
        seen = set()
        with path.open(encoding="utf-8") as fh:
            for line in fh:
                record = json.loads(line)
                if record["bid"] in seen:
                    continue
                snap = record["snap"]
                if not any(a["id"] == snap["rootId"] and a["side"] == 0 for a in snap["actors"]):
                    continue
                seen.add(record["bid"])
                yield json.dumps(dict(snap, mode_macro=False), separators=(",", ":"))
                if len(seen) == 4:
                    break


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("records", nargs="+", type=Path, help="normalized R_*.jsonl training files")
    ap.add_argument("--work", type=Path, default=HERE / "target/planb_pgo")
    ap.add_argument("--models", type=Path, default=HERE.parents[2] / "plan_b_ai")
    ap.add_argument("--llvm-profdata", type=Path, help="matching rustc LLVM version")
    args = ap.parse_args()
    root = args.work.resolve()
    models = args.models.resolve()
    sysroot = Path(subprocess.check_output(["rustc", "--print", "sysroot"], text=True).strip())
    tool = args.llvm_profdata or sysroot / "lib/rustlib" / TARGET / "bin/llvm-profdata.exe"
    if not tool.is_file():
        ap.error("rustup component llvm-tools-preview or --llvm-profdata required")
    lines = list(training_data(args.records))
    if not lines:
        ap.error("no player roots in training snapshots")
    data = ("\n".join(lines) + "\n").encode()
    print(f"Training snapshots: {len(lines)}, SHA256 {hashlib.sha256(data).hexdigest()}", flush=True)
    root.mkdir(parents=True, exist_ok=True)
    raw = Path(tempfile.mkdtemp(prefix="raw-", dir=root))
    merged = root / "training.profdata"

    def build(phase, path):
        env = dict(os.environ, CARGO_ENCODED_RUSTFLAGS=f"-Cprofile-{phase}={path}")
        out = root / phase
        subprocess.run(["cargo", "build", "--locked", "--offline", "--release", "--target", TARGET,
                        "--target-dir", out, "--no-default-features", "--bin", "plan_b_server"],
                       check=True, env=env, cwd=HERE)
        return out / TARGET / "release/plan_b_server.exe"

    instrumented = build("generate", raw)
    env = dict(os.environ, LLVM_PROFILE_FILE=str(raw / "%m-%p.profraw"), RAYON_NUM_THREADS="32",
               ORT_TRT_CACHE_DIR=str(HERE / "target/.trt_cache"))
    result = subprocess.run([instrumented, "--replay-stdin", "192", "--model", models / "gen88_afterstate.onnx",
                             "--head", models / "gen88_afterstate_head.bin", "--enemy-bc", models / "enemy_bc_v6.1.bin"],
                            env=env, input=data, stdout=subprocess.PIPE, check=True, cwd=HERE, timeout=600)
    rows = [json.loads(line[7:]) for line in result.stdout.splitlines() if line.startswith(b"REPLAY ")]
    if len(rows) != len(lines) or any(not r.get("ok") or not r.get("total_sims") for r in rows):
        raise SystemExit("incomplete training replay")
    profiles = sorted(raw.glob("*.profraw"))
    if not profiles:
        raise SystemExit("no instrumentation output")
    subprocess.run([tool, "merge", "-o", merged, *profiles], check=True)
    print(build("use", merged))


if __name__ == "__main__":
    main()
