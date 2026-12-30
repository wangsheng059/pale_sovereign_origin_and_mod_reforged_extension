"""Run deterministic slices of the actual game scripts in the project Squirrel VM."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
V = ROOT / "integration/pale_sovereign"
S = V / "pale_sovereign"
D = V / "scripts"
sys.path.insert(0, str(ROOT))
from tools.cavalry_tests.run_suite import SQ_EXE


def read(path):
    return path.read_text(encoding="utf-8")


def section(stem, start, end):
    content = read(S / (stem + ".nut"))
    first = content.index(start)
    return content[first:content.index(end, first + len(start))] + "\n"


def methods(stem, *keys):
    text = read(S / (stem + ".nut"))
    result = ""
    for method in keys:
        start = text.index(method + " <- ")
        line = text[start:text.index("\n", start)]
        result += line if line.rstrip().endswith(";") else text[start:text.index("\n};", start) + 3]
        result += "\n"
    return result


def source():
    data = read(S / "elemental/resistance_data.nut")
    return "".join([
        """::Math <- { floor=::floor, min=@(a,b) a<b?a:b, max=@(a,b) a>b?a:b,
            minf=@(a,b) a<b?a:b, maxf=@(a,b) a>b?a:b };
        ::Elemental <- {};
        local B={}, F={}, S={}, M={}, C={}, bit={CivilWar=1,Greenskins=2,Undead=4,HolyWar=8,BarbarianInvasion=16};
        """,
        data,
        methods("elemental/resistance", "E.zero"),
        section("elemental/resistance", "E.livingBeasts <-", "E.armorRows <-"),
        methods("elemental/damage", "E.round", "E.keepPositive", "E.hpLoss", "E.physical", "E.distribute"),
        "E.minimumDamage <- @() true;\n",
        methods("elemental/effects", "E.fracture"),
        methods("elemental/perks", "E.enemyPerks"),
        methods("bbfusion/roll", "B.quality", "B.slots"),
        section("faction_formations", "F.Lines <-", "F.lineDraw <-"),
        section("frontier_forces", "F.FrontierLines <-", "F.frontierFoot <-"),
        methods("frontier_forces", "F.frontRoll", "F.tribalSplit", "F.shamanSlots", "F.orcBiome"),
        methods("faction_governance", "F.slotCapacity"),
        methods("faction_battles", "F.waveBudget", "F.waveSeats"),
        methods("frontier_invasion", "F.crisisCandidates"),
        methods("faction_crisis", "F.crisisDebits"),
        methods("faction_undead_crisis", "F.overseerSlots"),
        methods("frontier_tactics", "F.pushDistance"),
        methods("frontier_diplomacy", "F.TribeRules", "F.tribeMood", "F.decayScore", "F.northStanding"),
        read(HERE / "rules.nut")
    ])


def resources():
    root = ROOT / "art/frontier_v46"
    assets = json.loads(read(root / "assets.json"))
    from PIL import Image
    for key, digest in assets["masters"].items():
        f = root / "masters" / (key + ".png")
        meta = json.loads(read(f.with_suffix(".json")))
        assert meta["prompt"] and meta["sha256"] == digest == hashlib.sha256(f.read_bytes()).hexdigest(), key
        with Image.open(f) as image:
            assert list(image.size) == meta["size"] and image.mode == meta["mode"]
            image.verify()
    for key, size in assets["paths"].items():
        with Image.open(V / "gfx" / key) as image:
            assert list(image.size) == size, key
            image.load()
            assert image.getbbox(), key
    aliases = dict(re.findall(r'^\s+(pale_mounted_\w+) = "(\w+)"', read(S / "elemental/resistance_data.nut"), re.M))
    variants = D / "entity/tactical/mounted"
    actual = {p.stem for p in variants.glob("pale_mounted_*.nut")}
    assert actual == set(aliases), actual ^ set(aliases)
    for name, rider in aliases.items():
        original = read(variants / (name + ".nut"))
        base = re.search(r'inherit\("scripts/entity/tactical/[^"]+/(\w+)"', original)
        assert base and base[1] == rider, (name, rider, base[1] if base else "")
    print("Mounted variants", len(aliases), "masters", len(assets["masters"]), "UI images", len(assets["paths"]))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sq", default=SQ_EXE, type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="frontier-logic-") as folder:
        p = Path(folder) / "rules.nut"
        data = source()
        p.write_text(data, encoding="utf-8")
        output = subprocess.run([str(args.sq), str(p)], capture_output=True, timeout=60)
        result = (output.stdout + output.stderr).decode("utf-8", "replace")
        print(result.strip())
        if "FRONTIER PASS" not in result or output.returncode:
            for n in re.findall(r"line = \((\d+)\)|line = (\d+)", result):
                print(data.splitlines()[int(n[0] or n[1])-1])
            raise SystemExit(1)
    resources()


if __name__ == "__main__":
    main()
