"""Run the faction probes in the existing isolated candidate game; never install them."""
import argparse
import json
from pathlib import Path
import sys
from datetime import datetime

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
import build
import candidate
import deploy

suite = deploy.run_suite


def run():
    parser = argparse.ArgumentParser()
    parser.add_argument("groups", nargs="+")
    parser.add_argument("--build", action="store_true")
    parser.add_argument("--installed-baseline", action="store_true")
    parser.add_argument("--timeout", type=int, default=210)
    args = parser.parse_args()
    if deploy.game_running():
        sys.exit("Game already running")
    with build.candidate_guard():
        manifest = deploy.read_json(build.MANIFEST)
        snapshot = ROOT.parent / manifest["snapshot"]
        if args.installed_baseline:
            paths = sorted((ROOT.parent / "data").glob("*.zip"))
            assert len(paths) == 19 and all("_tmp_" not in p.name for p in paths)
            files = {p.name: (p, build.file_sha(p)) for p in paths}
        else:
            if args.build:
                build.run_build(profile="modular")
            files = deploy.desired_files(manifest, snapshot, "modular", None)
        game = candidate.make_game(files, suite.move_to_recycle_bin)
        suite.use_game(game)
        before = suite.package_hashes()
        assert before == {name: digest for name, (_, digest) in files.items()}
        output = ROOT / "dist" / "faction_runs"
        output.mkdir(exist_ok=True)
        errors = []
        for group in args.groups:
            name = group
            path = Path(__file__).with_name(name + ".nut")
            if path.exists():
                suite.GROUPS[name] = {"file": str(path), "title": "Faction " + name}
            elif name in suite.GROUPS:
                path = suite.TESTS_DIR / suite.GROUPS[name]["file"]
            else:
                raise ValueError("Unknown test group " + name)
            print("Candidate", suite.digest(before), flush=True)
            verdict = suite.run_live_once(name, args.timeout, min(args.timeout, 115))
            assert before == suite.package_hashes()
            record = {"packages": before, "test": build.file_sha(path), "common": build.file_sha(suite.TESTS_DIR / "common.nut"),
                      "baseline": args.installed_baseline, "verdict": verdict}
            stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
            (output / f"{stamp}_{name}.json").write_text(json.dumps(record, indent=2, default=str), encoding="utf8")
            if verdict["rc"]:
                errors.append(name)
                if verdict["rc"] > 1 or not verdict["checks"]:
                    break
        return int(bool(errors))


if __name__ == "__main__":
    sys.exit(run())
