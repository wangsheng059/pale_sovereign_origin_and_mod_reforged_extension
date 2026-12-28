"""Stage the art department's lossless replacement masters through the existing game atlas exporters."""
from pathlib import Path
from importlib import import_module
from hashlib import sha256
import argparse
import json
import shutil
import sys

HERE = Path(__file__).resolve().parent
MOD = HERE.parents[1]
ART = HERE.parent
DEST = MOD / "integration/pale_sovereign"
OUT = MOD / "dist/faction_tactical"
MASTERS = HERE / "masters_tactical"
SOURCES = ["p3", "p4_1", "p4_2", "p4_34", "t5_dragon"]
sys.path[:0] = [str(ART / ("flight_" + family)) for family in [*SOURCES, "proof"]]
import flight_nb_core as nb
import p3_core as core


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def stage(module):
    families = ["p4_34", "t5_dragon", module] if module == "p3" else [module]
    dest = OUT / module
    temp = OUT / "inputs"
    temp.mkdir(exist_ok=True, parents=True)
    for family in families:
        inputs = temp / "mod_src" / "art" / ("flight_" + family) / "masters"
        inputs.mkdir(parents=True, exist_ok=True)
        for original in (ART / ("flight_" + family) / "masters").glob("master_*.png"):
            if "loading" in original.name or "sheet" in original.name:
                continue
            updated = MASTERS / original.name
            source = updated if updated.exists() else original
            if source == original and any(x in original.name for x in ("_folded", "_spread")) and "barding" not in original.name and original.name != "master_wyvern_young_spread.png":
                raise ValueError("Missing repaint: " + original.name)
            shutil.copyfile(source, inputs / source.name)
    exporter = import_module("repack_nb_" + module)
    exporter.MASTERS_DIR = inputs
    if module == "p3":
        exporter.ROOT = temp
    if module in ("p4_2", "t5_dragon"):
        exporter.PROOF_MASTERS = inputs
    if module == "p4_2":
        # The replacement master is already legless. Never re-run the legacy master-edit routine.
        exporter.BP.MASTERS_DIR = temp / "no-legacy-corrections"
    old = sys.argv
    try:
        sys.argv = [str(exporter.__file__), "--out-dir", str(dest)]
        exporter.main()
    finally:
        sys.argv = old
    compare(dest)


def compare(dest):
    pairs = {}
    for path in sorted((dest / "brushes").glob("*.brush")):
        current = DEST / "brushes" / path.name
        _, size, members = core.parse_brush_verify(path.read_bytes(), check_uv_overlap=True)
        _, old_size, old = core.parse_brush_verify(current.read_bytes(), check_uv_overlap=True)
        added, missing = sorted(set(members) - set(old)), sorted(set(old) - set(members))
        pairs[path.name] = dict(count=len(members), old_count=len(old), added=added, missing=missing,
                                old_size=list(old_size), size=list(size), brush_hash=digest(path))
        print(path.name, len(members), list(size), "diff", len(added), len(missing))
    record = dest / "layout.json"
    record.write_text(json.dumps(pairs, indent=2), encoding="utf8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("family", choices=SOURCES)
    args = parser.parse_args()
    stage(args.family)
