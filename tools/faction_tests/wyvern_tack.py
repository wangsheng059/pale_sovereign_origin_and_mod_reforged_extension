"""Run g176 against the existing isolated candidate (append --study to exercise the J juvenile rigs)."""
import argparse
import json
from pathlib import Path
import re
import struct
import sys

import check
import j_all

PAGES = ["folded", "spread", "half_air", "half_ground", "wing", "zero", "repair"]
RUNS = j_all.OUT
REF = j_all.REF


def verify(group, before, source):
    files = set(RUNS.glob("*_" + group + ".json")) - before.keys()
    if len(files) != 1:
        raise ValueError("Expected one fresh report")
    report = files.pop()
    record = json.loads(report.read_text(encoding="utf8"))
    v = record["verdict"]
    if record["test"] != check.build.file_sha(source):
        raise ValueError("Wrong test script")
    if v["captures"] != PAGES or v["capture_errors"]:
        raise ValueError("Missing or failed captures")
    rows = [r for r in v["pairs"] if r["scenario"] == "tack_fit"]
    frames, subjects = {}, None
    for page in PAGES:
        selected = [r for r in rows if r["page"] == page]
        identity = [(int(r["slot"]), r["actor"], r["mount"], r["armor"]) for r in selected]
        if [r[0] for r in identity] != list(range(10)) or len({r[1] for r in identity}) != 10:
            raise ValueError("Missing or duplicate subjects " + page)
        if subjects is not None and subjects != identity:
            raise ValueError("Subject or equipment changed " + page)
        subjects = identity
        f = REF / f"{group}_{page}.png"
        if f.stat().st_mtime_ns == before.get(f):
            raise ValueError("Stale frame " + page)
        raw = f.read_bytes()
        if (len(raw) < 100000 or raw[:8] != b"\x89PNG\r\n\x1a\n"
                or struct.unpack(">II", raw[16:24]) != (1920, 1080)):
            raise ValueError("Invalid frame " + page)
        digest = check.build.file_sha(f)
        if digest in frames.values():
            raise ValueError("Duplicate frame " + page)
        frames[f.name] = digest
    evidence = dict(report=report.name, test=record["test"], frames=frames, subjects=subjects,
                    checks=v["checks"], rc=v["rc"])
    output = RUNS / "generated" / (group + ".frames.json")
    output.write_text(json.dumps(evidence, indent=2) + "\n", encoding="utf8")
    print(f"{group}: {len(rows)} live poses, {len(frames)} frames, {output}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--obs", action="store_true")
    parser.add_argument("--study", action="store_true")
    parser.add_argument("--plan", action="store_true")
    parser.add_argument("--tag", default="")
    args = parser.parse_args()
    if not re.fullmatch("[a-zA-Z0-9]*", args.tag):
        parser.error("Alphanumeric --tag required")
    group = ("g176j" if args.study else "g176n") + args.tag
    code = Path(__file__).with_name("g176.nut").read_text(encoding="utf8")
    marker = "local study = false; // TACK_STUDY"
    if code.count(marker) != 1:
        raise ValueError("Missing study switch")
    source = RUNS / "generated" / (group + ".nut")
    source.parent.mkdir(exist_ok=True, parents=True)
    source.write_bytes(code.replace("g176", group).replace(marker, "local study = " + json.dumps(args.study) + ";").encode())
    check.FIELD_J_GROUPS.add(group)
    check.suite.GROUPS[group] = {"file": str(source), "title": "Wyvern tack " + group}
    ok, msg = check.suite.compile_nut(source)
    if not ok:
        raise ValueError("Squirrel compilation failed: " + msg)
    check.suite.build_group_zip_bytes(group)
    print(group, "10 riders, 7 pages, OBS" if args.obs else "10 riders, 7 pages", flush=True)
    if args.plan:
        return 0
    old = {f: f.stat().st_mtime_ns for folder in (RUNS, REF) for f in folder.glob("*" + group + "*")}
    previous = sys.argv
    try:
        sys.argv = [str(j_all.HERE / "check.py"), group, "--timeout", "290"]
        with j_all.active_display(use_obs=args.obs):
            rc = check.run()
    finally:
        sys.argv = previous
    try:
        verify(group, old, source)
    except (KeyError, OSError, ValueError) as e:
        print("Evidence error:", e, file=sys.stderr)
        return rc or 1
    return rc


if __name__ == "__main__":
    sys.exit(main())
