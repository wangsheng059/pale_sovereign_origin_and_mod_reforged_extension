"""One-off historical unit scope for the guarded G9 candidate test. Never deploys."""
from __future__ import annotations

import argparse
import contextlib
import io
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
import deploy
from deploy_checks import NON_UNITS, UNIT_SCRIPT

suite = deploy.run_suite
OUT = ROOT / "dist" / "v61_ai"
TESTS = ROOT / "tools" / "cavalry_tests"


def roster(data, ref, include_legacy):
    paths = subprocess.check_output(["git", "diff", "--no-renames", "--name-only", "--diff-filter=AM",
                                     ref, "HEAD", "--", "*.nut"], cwd=ROOT).decode().splitlines()
    changed = {path[path.index("scripts/"):] for path in paths if "scripts/" in path}
    units = set()
    for path in data.glob("*.zip"):
        if not path.name.startswith(("zz_local_", "mod_reforged_core")):
            continue
        with ZipFile(path) as package:
            for member in package.namelist():
                if not UNIT_SCRIPT.fullmatch(member) and member != "scripts/entity/tactical/ph_dreadwolf.nut":
                    continue
                name = member.rsplit(".", 1)[0]
                if name.removeprefix("scripts/entity/tactical/") in NON_UNITS:
                    continue
                if (include_legacy or member in changed or path.name.startswith("mod_reforged_core")
                        or "/bgp_undead/" in member or "/bgp_pet/" in member):
                    units.add(name)
    return sorted(units)


# Record the first intact actor of each variant immediately before the six death routes.
PROBE = """
            if (_how[0] == "plain")
            {
                stage = "agent";
                local ai = unit.getAIAgent(), behavior = "", skills = "";
                if (ai != null && !::MSU.isNull(ai))
                    foreach (b in ai.m.Behaviors)
                        if (b != null) behavior += b.ClassName + ",";
                foreach (sk in unit.getSkills().query(::Const.SkillType.Active))
                    if (sk != null && !sk.isGarbage()) skills += sk.getID() + ",";
                T.logPair(_script, { variant = _champion ? 1 : 0,
                    agent = ai == null || ::MSU.isNull(ai) ? "-" : ai.ClassName,
                    behavior = behavior.len() ? behavior : "-", skills = skills.len() ? skills : "-" });
            }
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--since", default="v4.4.0")
    parser.add_argument("--all-local", action="store_true")
    parser.add_argument("--match", default=".")
    parser.add_argument("--run", action="store_true")
    parser.add_argument("--label", default="roster")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9_-]+", args.label):
        parser.error("Invalid label")
    with deploy.candidate_guard():
        suite.use_game(deploy.candidate.GAME, TESTS)
        manifest = deploy.read_json(deploy.MANIFEST)
        desired = deploy.desired_files(manifest, ROOT.parent / manifest["snapshot"], "modular", [])
        packages = {name: checksum for name, (_, checksum) in desired.items()}
        if suite.package_hashes() != packages:
            raise SystemExit("First prepare the current mirror with deploy.py modular --build --test-only")
        units = [u for u in roster(suite.DATA_DIR, args.since, args.all_local) if re.search(args.match, u)]
        if not units:
            raise SystemExit("Empty scope")
        print(f"Candidate scope = {len(units)} units, including available champion variants")
        if not args.run:
            return
        OUT.mkdir(parents=True, exist_ok=True)
        suite.DEATH_UNITS = units
        with tempfile.TemporaryDirectory(dir=OUT) as folder:
            tests = Path(folder)
            name = suite.GROUPS["g9"]["file"]
            marker = "            unit.onSpawned();"
            script = (TESTS / name).read_text(encoding="utf8")
            if script.count(marker) != 1:
                raise ValueError("G9 actor lifecycle has changed")
            (tests / name).write_text(script.replace(marker, marker + PROBE), encoding="utf8")
            shutil.copyfile(TESTS / "common.nut", tests / "common.nut")
            suite.use_game(deploy.candidate.GAME, tests)
            capture = io.StringIO()
            with contextlib.redirect_stdout(capture):
                result = suite.run_live_once("g9", 1800, 300)
            for line in capture.getvalue().splitlines():
                if "[PAIR]" not in line:
                    print(line)
        if suite.package_hashes() != packages:
            raise RuntimeError("Candidate package drift")
        rows = result.get("pairs", [])
        missing = sorted(set(units) - {p["scenario"] for p in rows if p["variant"] == "0"})
        if missing:
            print("Missing:", missing[:10])
        result.update(packages=packages, scope=units, missing=missing)
        (OUT / f"{args.label}.json").write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf8")
        print("Actors without agent/behaviors:", [p["scenario"] for p in rows if "-" in (p["agent"], p["behavior"])])
        return result["rc"] or int(bool(missing))


if __name__ == "__main__":
    sys.exit(main())
