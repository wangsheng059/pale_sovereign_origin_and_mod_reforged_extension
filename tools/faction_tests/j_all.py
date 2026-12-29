"""Capture the J roster in the existing isolated candidate. No build or install is performed.

From mod_src:
    python -B -X utf8 tools/faction_tests/j_all.py --candidate --plan
    python -B -u -X utf8 tools/faction_tests/j_all.py --candidate
    python -B -u -X utf8 tools/faction_tests/j_all.py --candidate --only noble_gryphon_knight orc_wyvern_rider --double

Without --candidate, use only the visual changes already registered by the game.
"""
import argparse
from contextlib import contextmanager
import ctypes
import subprocess
import time
import json
from pathlib import Path
import re
import struct
import sys

import check

HERE = Path(__file__).resolve().parent
OUT = check.ROOT / "dist/faction_runs"
REF = check.ROOT / "dist/faction_refs"
ROSTER = HERE / "j_all_roster.json"
KINDS = {"beast", "foot", "guard", "hire", "mounted", "pet", "raised", "rider", "trial"}


class FrameReader:
    def __init__(self):
        self.worker = None
        self.log = None

    def launch(self, hwnd):
        self.close()
        logs = check.ROOT / "dist/field_study"
        logs.mkdir(exist_ok=True, parents=True)
        self.log = (logs / f"obs-{hwnd}.txt").open("wb")
        self.worker = subprocess.Popen(
            [sys.executable, "-B", "-X", "utf8", "-u", str(HERE / "j_capture.py"), str(hwnd)],
            stdin=subprocess.PIPE, stdout=self.log, stderr=subprocess.STDOUT,
            creationflags=subprocess.CREATE_NO_WINDOW)

    def capture(self, name):
        if not self.worker or self.worker.poll() is not None:
            raise RuntimeError("OBS game capture is not available for " + name)
        path = REF / (name + ".png")
        previous = path.stat().st_mtime_ns if path.exists() else None
        self.worker.stdin.write((name + "\n").encode("ascii"))
        self.worker.stdin.flush()
        limit = time.monotonic() + 3.5
        while time.monotonic() < limit:
            if path.exists() and path.stat().st_mtime_ns != previous:
                return
            time.sleep(.05)
        raise RuntimeError("No new game frame for " + name)

    def close(self):
        if self.worker:
            try:
                self.worker.communicate(b"close\n", timeout=6)
            except subprocess.TimeoutExpired:
                self.worker.terminate()
                self.worker.wait()
            finally:
                self.log.close()
                self.worker = None


@contextmanager
def active_display(use_obs=False):
    """Keep the isolated renderer presenting for the duration of this capture only."""
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    request = kernel.SetThreadExecutionState
    request.argtypes = [ctypes.c_uint32]
    request.restype = ctypes.c_uint32
    previous = request(0x80000003)
    if not previous:
        raise ctypes.WinError(ctypes.get_last_error())
    lower = check.suite.lower_sfml_window
    reader = FrameReader() if use_obs else None
    check.field_reader = reader
    try:
        # Avoid occluding the SFML window with the rest of the desktop.
        def show_client(pids):
            handle = check.suite.find_sfml_hwnd(pids)
            if not handle:
                return False
            user = ctypes.WinDLL("user32")
            window = ctypes.c_void_p(handle)
            user.SetWindowPos(window, 0, 0, 0, 0, 0, 0x43)
            active = user.SetForegroundWindow(window)
            print(f"Isolated client {handle}, activated {active}", flush=True)
            if reader:
                reader.launch(handle)
            return True
        check.suite.lower_sfml_window = show_client
        yield
    finally:
        check.suite.lower_sfml_window = lower
        request(previous)
        check.field_reader = None
        if reader:
            reader.close()


def rows_for(args):
    values = json.loads(args.roster.read_text(encoding="utf-8-sig"))
    if not isinstance(values, list) or not values:
        raise ValueError("Expected a nonempty array of tactical subjects")
    rows = {}
    for item in values:
        key = item["key"]
        if key in rows:
            raise ValueError(f"Duplicate key {key}")
        row = dict(key=key, kind=item.get("kind", "foot"), role=item.get("role", key),
                   path=item.get("path", "scripts/entity/tactical/enemies/" + key),
                   mount=item.get("mount") or "", hub=item.get("hub", ""),
                   armor=item.get("armor", ""), troop=item.get("troop", "BanditThug"))
        if row["kind"] not in KINDS or not re.fullmatch(r"scripts/entity/tactical/[\w/]+", row["path"], re.ASCII):
            raise ValueError(f"Invalid kind or tactical script for {key}")
        for k, v in row.items():
            if k != "path" and not re.fullmatch(r"[A-Za-z0-9_]*", v):
                raise ValueError(f"Invalid {k} in {key}")
        if not row["key"] or not row["troop"] or not row["role"]:
            raise ValueError(f"Missing identity in {key}")
        if row["kind"] == "guard" and row["hub"] not in {"north", "south", "court", "holy"}:
            raise ValueError(f"Invalid hub for {key}")
        if row["kind"] in {"rider", "mounted", "trial"} and not row["mount"]:
            raise ValueError(f"Mount missing for {key}")
        rows[key] = row
    selected = args.only or list(rows)
    if len(selected) != len(set(selected)) or set(selected) - rows.keys():
        raise ValueError(f"Repeat or unknown key in --only: {set(selected) - rows.keys()}")
    return [rows[k] for k in selected]


def plans(args):
    rows = rows_for(args)
    pages = [rows[i:i + args.page_size] for i in range(0, len(rows), args.page_size)]
    if len(pages) > 1 and len(pages[-1]) == 1:
        pages[-1].insert(0, pages[-2].pop())
    split = len(pages) if len(pages) <= 7 else (len(pages) + 1) // 2
    suffix = args.tag or ("subset" if args.only else "")
    groups = {}
    for batch, section in [("a", pages[:split]), ("b", pages[split:])]:
        if not section or args.batch and args.batch != batch:
            continue
        name = "g174" + batch + suffix
        expected = {}
        for n, members in enumerate(section, 1):
            keys = [row["key"] for row in members]
            for mode in (("normal", "night", "adjacent") if args.lighting else ("normal", "adjacent")):
                expected[f"{mode}_{n:02}"] = keys
            if args.double:
                for i in range(0, len(keys), 4):
                    expected[f"double_{n:02}_{1 + i // 4:02}"] = keys[i:i + 4]
        groups[name] = (section, expected)
    if not groups:
        raise ValueError("No subjects in requested batch")
    return groups


def render(name, section, args):
    def literal(row):
        return "{" + ",".join(f"{key}={json.dumps(value)}" for key, value in row.items()) + "}"

    chunks = ["[\n    " + ",\n    ".join(map(literal, members)) + "\n]" for members in section]
    text = (HERE / "g174.nut").read_text(encoding="utf8").replace("g174", name)
    changes = {
        "local batches = []; // J_ALL_BATCHES": "local batches = [\n" + ",\n".join(chunks) + "\n];",
        "local explicitJ = false; // J_ALL_EXPLICIT": f"local explicitJ = {json.dumps(args.candidate)};",
        "local keepEnemy = false; // J_ALL_ENEMY": f"local keepEnemy = {json.dumps(args.enemy)};",
        "local doubles = false; // J_ALL_DOUBLE": f"local doubles = {json.dumps(args.double)};",
        "local compareLight = false; // J_ALL_LIGHTING": f"local compareLight = {json.dumps(args.lighting)};",
        "local closedRing = false; // J_ALL_RING": f"local closedRing = {json.dumps(args.ring)};",
    }
    for marker, value in changes.items():
        if text.count(marker) != 1:
            raise ValueError(f"Missing template marker {marker}")
        text = text.replace(marker, value)
    return text


def check_evidence(name, expected, old):
    reports = sorted(set(OUT.glob(f"*_{name}.json")) - old.keys())
    if len(reports) != 1:
        raise ValueError(f"{name} expected a single fresh report, got {len(reports)}")
    path = reports[0]
    report = json.loads(path.read_text(encoding="utf8"))
    verdict = report["verdict"]
    if report["test"] != check.build.file_sha(OUT / "generated" / f"{name}.nut"):
        raise ValueError(f"Unexpected script in {path}")
    if verdict["rc"] or verdict["capture_errors"] or verdict["captures"] != list(expected):
        raise ValueError(f"Missing or failed captures in {path}")
    poses = [row for row in verdict["pairs"] if row["scenario"] == "field_pose"]
    if any(page.startswith("night_") for page in expected):
        lights = [row for row in verdict["pairs"] if row["scenario"] == "field_light"]
        if [row["page"] for row in lights] != list(expected):
            raise ValueError(f"Incomplete same-battle lighting checks in {path}")
        for row in lights:
            sample = row["page"].startswith("night_")
            if (row["comparison"] != "true" or row["gameplayNight"] != "false"
                    or (row["nightSample"] == "true") != sample
                    or (row["period"] != row["worldPeriod"]) != sample):
                raise ValueError(f"Unexpected ambient light sample {row}")
    layers = {(row["page"], row["key"]) for row in verdict["pairs"] if row["scenario"] == "field_layers"}
    if len(poses) != sum(map(len, expected.values())):
        raise ValueError(f"Unexpected sample count in {path}")
    actors, hashes = {}, {}
    for page, keys in expected.items():
        rows = [row for row in poses if row["page"] == page]
        if [row["key"] for row in rows] != keys or len({row["tile"] for row in rows}) != len(rows):
            raise ValueError(f"Unexpected layout on {name}/{page}")
        for row in rows:
            k = row["key"]
            if not {"screenX", "screenY", "zoom", "artwork", "mount", "front", "body", "socket"} <= row.keys():
                raise ValueError(f"Incomplete pose for {k} on {page}")
            if (page, k) not in layers or actors.setdefault(k, row["actor"]) != row["actor"]:
                raise ValueError(f"Missing layers or new actor for {k} on {page}")
            if float(row["zoom"]) != (2 if page.startswith("double_") else 1):
                raise ValueError(f"Unexpected zoom for {k} on {page}")
        frame = REF / f"{name}_{page}.png"
        if frame.stat().st_mtime_ns == old.get(frame):
            raise ValueError(f"Stale frame {frame}")
        with frame.open("rb") as stream:
            header = stream.read(24)
        if header[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", header[16:24]) != (1920, 1080):
            raise ValueError(f"Unexpected client dimensions {frame}")
        # PrintWindow can report success while still returning the last presented frame.
        digest = check.build.file_sha(frame)
        if digest in hashes.values():
            previous = next(key for key, value in hashes.items() if value == digest)
            raise ValueError(f"Repeated client frame: {frame.name} matches {previous}")
        hashes[frame.name] = digest
    record = dict(report=path.name, test=report["test"], pages=expected, frames=hashes)
    dest = OUT / "generated" / f"{name}.frames.json"
    dest.write_text(json.dumps(record, indent=2) + "\n", encoding="utf8")
    print(f"{name} verified {len(actors)} actors / {len(hashes)} frames: {dest}", flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--roster", type=Path, default=ROSTER)
    p.add_argument("--plan", action="store_true", help="Prepare, compile and inspect generated probes only")
    p.add_argument("--candidate", action="store_true", help="Explicitly load pale_sovereign/field_j_all")
    p.add_argument("--obs", action="store_true", help="Use the local OBS 27.2 Game Capture plugin")
    p.add_argument("--ring", action="store_true", help="Stage seven subjects in a central hex and its six neighbours")
    p.add_argument("--double", action="store_true", help="Also capture twice-size groups of four")
    p.add_argument("--lighting", action="store_true",
                   help="Compare clear daylight and night lighting on the same field without changing gameplay time")
    p.add_argument("--enemy", action="store_true", help="Retain native enemy allegiance")
    p.add_argument("--batch", choices=["a", "b"])
    p.add_argument("--tag", default="", help="Optional alphanumeric suffix for separate evidence")
    p.add_argument("--only", nargs="+", metavar="KEY")
    p.add_argument("--page-size", type=int, choices=range(3, 11), default=10)
    p.add_argument("--timeout", type=int, help="Per campaign limit in seconds")
    args = p.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9]*", args.tag):
        p.error("Invalid group tag")
    if args.ring:
        if args.double or len(rows_for(args)) % 7 or not args.tag:
            p.error("--ring requires a separate tag, full groups of seven and the normal camera")
        args.page_size = 7
    groups = plans(args)
    generated = OUT / "generated"
    generated.mkdir(parents=True, exist_ok=True)
    limit = args.timeout or max(300, 110 + 6 * max(len(expected) for _, expected in groups.values()))
    for name, (section, expected) in groups.items():
        source = generated / f"{name}.nut"
        source.write_bytes(render(name, section, args).encode("utf8"))
        check.FIELD_J_GROUPS.add(name)
        check.suite.GROUPS[name] = {"title": "J roster " + name, "file": str(source)}
        ok, msg = check.suite.compile_nut(source)
        if not ok:
            raise ValueError(f"{name} compilation failed: {msg}")
        check.suite.build_group_zip_bytes(name)
        print(f"{name}: {sum(map(len, section))} actors, {len(expected)} captures, timeout {limit}s", flush=True)
    if args.plan:
        return 0

    # Reuse the protected candidate runner and its existing screenshot monitor.
    old = {f: f.stat().st_mtime_ns for folder in (OUT, REF) for f in folder.glob("*g174*")}
    argv = sys.argv
    try:
        sys.argv = [str(HERE / "check.py"), *groups, "--timeout", str(limit)]
        with active_display(args.obs):
            rc = check.run()
    finally:
        sys.argv = argv
    for name, (_, expected) in groups.items():
        try:
            check_evidence(name, expected, old)
        except (KeyError, ValueError, OSError) as e:
            print(f"Evidence error: {e}", file=sys.stderr)
            rc = rc or 1
    return rc


if __name__ == "__main__":
    sys.exit(main())
