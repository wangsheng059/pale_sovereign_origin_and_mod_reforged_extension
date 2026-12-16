#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Runner & negative-injection verifier for standalone Squirrel Plan B fatigue test (#128).

Verifies:
  1. Real `tools/ai_bench/test_plan_b_fatigue.nut` passes (rc == 0, empty stderr, exact PASS marker).
  2. Negative check A: injected `assert(false);` is caught as FAIL even if `sq.exe` exits 0.
  3. Negative check B: removing `queue = ...` from `::BGP.HooksMod` is caught as FAIL even if `sq.exe` exits 0.
"""
from __future__ import annotations

import re
import subprocess
import sys
import tempfile
from pathlib import Path

SQ_EXE = Path(
    r"C:\Users\61014\Documents\Codex\2026-12-11\rust-state-rs-policy-rs-bgp"
    r"\work\gen88_dec14_state4\squirrel-3.2\sq.exe"
)
MOD_SRC = Path(r"D:\Battle Brothers V1.5.2.3\mod_src")
REAL_SCRIPT = MOD_SRC / "tools" / "ai_bench" / "test_plan_b_fatigue.nut"
PASS_MARKER = "PASS: 96 client payloads, 288 bag action checks"


def run_sq(script_path: Path) -> tuple[bool, int, str, str]:
    """Execute a Squirrel script with sq.exe and enforce strict PASS semantics."""
    proc = subprocess.run(
        [str(SQ_EXE), str(script_path)],
        cwd=str(MOD_SRC),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=60,
    )
    ok = (
        proc.returncode == 0
        and proc.stderr.strip() == ""
        and PASS_MARKER in proc.stdout
    )
    return ok, proc.returncode, proc.stdout, proc.stderr


def _run_temp_variant(label: str, content: str) -> tuple[bool, int, str, str]:
    tmp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            suffix=".nut",
            prefix=f"_tmp_{label}_",
            encoding="utf-8",
            newline="\n",
            delete=False,
        ) as fh:
            fh.write(content)
            tmp_path = Path(fh.name)
        return run_sq(tmp_path)
    finally:
        if tmp_path is not None and tmp_path.exists():
            tmp_path.unlink()


def main() -> int:
    if not SQ_EXE.exists():
        print(f"ERROR: sq.exe not found at {SQ_EXE}", file=sys.stderr)
        return 2
    if not REAL_SCRIPT.exists():
        print(f"ERROR: test script not found at {REAL_SCRIPT}", file=sys.stderr)
        return 2

    # 1. Real script MUST PASS
    ok, rc, out, err = run_sq(REAL_SCRIPT)
    print(f"[REAL] ok={ok} rc={rc} stdout={out.strip()!r} stderr={err.strip()!r}")
    if not ok:
        print("FAIL: real test_plan_b_fatigue.nut did not pass strict check", file=sys.stderr)
        return 1

    orig_src = REAL_SCRIPT.read_text(encoding="utf-8")

    # 2. Negative check A: inject failing assert(false);
    marker_line = 'print("PASS: 96 client payloads, 288 bag action checks\\n");'
    assert marker_line in orig_src, "PASS print line not found in test_plan_b_fatigue.nut"
    neg_assert_src = orig_src.replace(marker_line, "assert(false);\n" + marker_line, 1)
    ok_a, rc_a, out_a, err_a = _run_temp_variant("neg_assert", neg_assert_src)
    print(f"[NEG_ASSERT] ok={ok_a} rc={rc_a} stdout={out_a.strip()!r} stderr={err_a.strip()[:160]!r}")
    if ok_a:
        print("FAIL: negative check A (assert(false)) was NOT detected as failure!", file=sys.stderr)
        return 1

    # 3. Negative check B: remove `queue = ...` from `::BGP.HooksMod`
    neg_queue_src, n_sub = re.subn(
        r",\s*queue\s*=\s*@\(deps,\s*fn,\s*bucket\s*=\s*0\)\s*null",
        "",
        orig_src,
        count=1,
    )
    assert n_sub == 1, "Failed to strip queue mock from ::BGP.HooksMod"
    ok_b, rc_b, out_b, err_b = _run_temp_variant("neg_missing_queue", neg_queue_src)
    print(f"[NEG_MISSING_QUEUE] ok={ok_b} rc={rc_b} stdout={out_b.strip()!r} stderr={err_b.strip()[:160]!r}")
    if ok_b:
        print("FAIL: negative check B (missing HooksMod.queue) was NOT detected as failure!", file=sys.stderr)
        return 1

    print("ALL CHECKS PASSED: real=PASS (96 payloads / 288 checks), neg_assert=CAUGHT, neg_missing_queue=CAUGHT")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
