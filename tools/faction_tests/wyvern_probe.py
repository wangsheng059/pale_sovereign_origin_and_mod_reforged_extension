"""Capture native wyvern transitions on the isolated client. No build, deploy or save writes.

From mod_src:
    python -B -X utf8 tools/faction_tests/wyvern_probe.py --plan
    python -B -u -X utf8 tools/faction_tests/wyvern_probe.py --installed-baseline --obs
    python -B -u -X utf8 tools/faction_tests/wyvern_probe.py --candidate --obs
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import struct
import sys

import check
from j_all import active_display

HERE = Path(__file__).resolve().parent
RUNS = check.ROOT / "dist/faction_runs"
REF = check.ROOT / "dist/faction_refs"
PAGES = ["spawn", "reverse", "land", "air", "hurt", "phase2"]


def verify(group, before, script):
    reports = sorted(set(RUNS.glob(f"*_{group}.json")) - before.keys())
    if len(reports) != 1:
        raise ValueError("No unique fresh report")
    path = reports[0]
    report = json.loads(path.read_text("utf8"))
    verdict = report["verdict"]
    if report["test"] != check.build.file_sha(script):
        raise ValueError("Wrong probe source")
    if verdict["capture_errors"] or verdict["captures"] != PAGES:
        raise ValueError("Capture failure")
    poses = [r for r in verdict["pairs"] if r["scenario"] == "wyvern_pose"]
    layers = Counter((r["key"], r["page"]) for r in verdict["pairs"] if r["scenario"] == "wyvern_layer")
    if len(poses) != 8 * len(PAGES) or any(layers[r["key"], r["page"]] != int(r["layers"]) for r in poses):
        raise ValueError("Incomplete layers")
    frames = {}
    order = None
    for page in PAGES:
        current = [(r["key"], r["actor"]) for r in poses if r["page"] == page]
        if len(set(current)) != 8 or order is not None and current != order:
            raise ValueError(f"Changed subjects in {page}")
        order = current
        f = REF / f"{group}_{page}.png"
        if before.get(f) == f.stat().st_mtime_ns:
            raise ValueError("Stale " + f.name)
        raw = f.read_bytes()
        if raw[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", raw[16:24]) != (1920, 1080) or len(raw) < 100000:
            raise ValueError("Invalid image " + f.name)
        digest = check.build.file_sha(f)
        if digest in frames.values():
            raise ValueError("Duplicate image " + f.name)
        frames[f.name] = digest
    dest = RUNS / "generated" / f"{group}.frames.json"
    dest.write_text(json.dumps(dict(report=path.name, test=report["test"], frames=frames,
                                    subjects=order, checks=verdict["checks"], rc=verdict["rc"]),
                               indent=2) + "\n", encoding="utf8")
    print(f"{group}: {len(poses)} snapshots, {sum(layers.values())} layers, evidence {dest}", flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    choice = p.add_mutually_exclusive_group()
    choice.add_argument("--candidate", action="store_true", help="Once per subject, opt into FieldJAll")
    choice.add_argument("--installed-baseline", action="store_true", help="Use the installed packages in the mirror")
    p.add_argument("--tag", default="", help="Optional unique alphanumeric suffix")
    p.add_argument("--obs", action="store_true", help="Use the same game capture as j_all.py")
    p.add_argument("--plan", action="store_true", help="Compile and package only")
    p.add_argument("--timeout", type=int, default=280)
    args = p.parse_args()
    if not re.fullmatch("[A-Za-z0-9]*", args.tag):
        p.error("Invalid tag")
    group = ("g175candidate" if args.candidate else "g175stock") + args.tag
    template = (HERE / "g175.nut").read_text(encoding="utf8")
    marker = "local candidate = false; // WYVERN_CANDIDATE"
    if template.count(marker) != 1:
        raise ValueError("Missing probe marker")
    code = template.replace("g175", group).replace(marker, f"local candidate = {json.dumps(args.candidate)};")
    script = RUNS / "generated" / (group + ".nut")
    script.parent.mkdir(parents=True, exist_ok=True)
    script.write_bytes(code.encode("utf8"))
    check.FIELD_J_GROUPS.add(group)
    check.suite.GROUPS[group] = {"title": "Wyvern transitions " + group, "file": str(script)}
    ok, msg = check.suite.compile_nut(script)
    if not ok:
        raise ValueError("Squirrel compilation failed: " + msg)
    check.suite.build_group_zip_bytes(group)
    print(f"{group}: 8 subjects, {len(PAGES)} captures, one registration per candidate", flush=True)
    if args.plan:
        return 0
    before = {f: f.stat().st_mtime_ns for p in (RUNS, REF) for f in p.glob("*" + group + "*")}
    argv = sys.argv
    try:
        sys.argv = [str(HERE / "check.py"), group, "--timeout", str(args.timeout)]
        if args.installed_baseline:
            sys.argv.append("--installed-baseline")
        with active_display(use_obs=args.obs):
            rc = check.run()
    finally:
        sys.argv = argv
    try:
        verify(group, before, script)
    except (KeyError, ValueError, OSError) as e:
        print("Evidence error:", e, file=sys.stderr)
        return rc or 1
    return rc


if __name__ == "__main__":
    sys.exit(main())
